import AppKit
import Observation

@Observable @MainActor
final class WorkspaceStore {
    let accessibility = AccessibilityService()
    var groups: [Ventanica] = []
    var hasAccess = false
    private let shortcuts = TabShortcutMonitor()
    @ObservationIgnored private var workspaceSelectionRevision = 0
    var tabShortcutsEnabled = UserDefaults.standard.object(forKey: "tabShortcutsEnabled") as? Bool ?? true {
        didSet {
            guard oldValue != tabShortcutsEnabled else { return }
            UserDefaults.standard.set(tabShortcutsEnabled, forKey: "tabShortcutsEnabled")
            updateShortcuts()
        }
    }
    var workspacesEnabled = UserDefaults.standard.bool(forKey: "workspacesEnabled") {
        didSet {
            guard oldValue != workspacesEnabled else { return }
            workspaceSelectionRevision += 1
            UserDefaults.standard.set(workspacesEnabled, forKey: "workspacesEnabled")
            updateShortcuts()
        }
    }
    var workspaces = UserDefaults.standard.data(forKey: "workspaces")
        .flatMap { try? JSONDecoder().decode([WorkspaceDefinition].self, from: $0) } ?? [] {
        didSet {
            workspaceSelectionRevision += 1
            if let data = try? JSONEncoder().encode(workspaces) {
                UserDefaults.standard.set(data, forKey: "workspaces")
            }
        }
    }
    private let creationMonitor = WindowCreationMonitor()
    var autoGroupWindows = UserDefaults.standard.object(forKey: "autoGroupWindows") as? Bool ?? true {
        didSet {
            guard oldValue != autoGroupWindows else { return }
            UserDefaults.standard.set(autoGroupWindows, forKey: "autoGroupWindows")
            updateCreationMonitor()
        }
    }
    var excludedApps = UserDefaults.standard.dictionary(forKey: "excludedApps") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(excludedApps, forKey: "excludedApps") }
    }

    var renameRules = UserDefaults.standard.data(forKey: "tabRenameRules")
        .flatMap { try? JSONDecoder().decode([TabRenameRule].self, from: $0) } ?? [] {
        didSet {
            if let data = try? JSONEncoder().encode(renameRules) {
                UserDefaults.standard.set(data, forKey: "tabRenameRules")
            }
            for group in groups {
                let updated = group.windows.map(namedWindow)
                if updated.map(\.automaticRule) != group.windows.map(\.automaticRule) {
                    group.windows = updated
                    controllers[group.id]?.refreshTitle()
                }
            }
        }
    }

    private func namedWindow(_ member: ManagedWindow) -> ManagedWindow {
        var window = member
        window.automaticRule = TabRenameRule.match(member.title, rules: renameRules)
        return window
    }

    var appRules = UserDefaults.standard.data(forKey: "appRules")
        .flatMap { try? JSONDecoder().decode([AppGroupingRule].self, from: $0) } ?? [] {
        didSet {
            if let data = try? JSONEncoder().encode(appRules) {
                UserDefaults.standard.set(data, forKey: "appRules")
            }
        }
    }

    private func automaticKey(_ pid: pid_t) -> GroupingKey? {
        GroupingKey.resolve(pid: pid, bundleID: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
                            rules: appRules, excluded: excludedApps)
    }

    var message: String?
    var draggedTab: TabDragPayload?
    @ObservationIgnored var lastTabDrop = Date.distantPast
    @ObservationIgnored lazy var tabDragging = LiveTabDragCoordinator(store: self)
    private(set) var recoveryWindows: [ManagedWindow] = []
    private(set) var isGroupingApps = false
    private var controllers: [UUID: VentanicaWindowController] = [:]
    private var timer: Timer?
    private var closureTracker = WindowClosureTracker<CGWindowID>()
    private var counter = 0
    private let presentation = DropPresentation()
    private let colorPicker = VentanicaColorPicker()
    private var dragMonitor: WindowDragMonitor?
    private var windowInteractionMonitor: Any?

    func start() {
        guard timer == nil else { return }
        let monitor = WindowDragMonitor(accessibility: accessibility)
        monitor.mayDrag = { [weak self] window in self?.group(containing: window) == nil }
        monitor.onHover = { [weak self] source, point in self?.hover(source, at: point) }
        monitor.onDrop = { [weak self] source, point in self?.drop(source, at: point) }
        dragMonitor = monitor
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer?.tolerance = 0.15
    }

    func requestAccess() { accessibility.requestAccess() }

    func groupAppsInGrupico(automatic: Bool = false) {
        guard accessibility.isTrusted else {
            if !automatic { requestAccess() }
            return
        }
        guard !isGroupingApps else { return }
        isGroupingApps = true
        // Let the menu finish tracking before moving any windows. Take one
        // current-Space snapshot before the first group changes their geometry.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            defer { self.isGroupingApps = false }
            guard !automatic || (self.autoGroupWindows && self.hasAccess) else { return }
            self.groupCurrentSpaceWindowsByApp(automatic: automatic)
        }
    }

    private func groupCurrentSpaceWindowsByApp(automatic: Bool) {
        guard accessibility.isTrusted else { return }
        let windows = accessibility.visibleWindows().filter {
            !accessibility.isMinimized($0) && accessibility.canManage($0)
        }
        var buckets: [GroupingKey: [ManagedWindow]] = [:]
        var order: [GroupingKey] = []
        for window in windows {
            guard let key = automatic ? automaticKey(window.pid) : GroupingKey.process(window.pid) else { continue }
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(window)
        }
        for key in order {
            guard let members = buckets[key], members.count > 1 else { continue }
            groupAppWindows(members, key: key)
        }
    }

    private func updateCreationMonitor() {
        guard hasAccess, autoGroupWindows else {
            creationMonitor.stop()
            return
        }
        // Creation notifications do not include windows already open when
        // monitoring starts. Queue one scan, then listen only for new windows.
        groupAppsInGrupico(automatic: true)
        creationMonitor.start { [weak self] pid, created, launched in
            guard let self, self.hasAccess, self.autoGroupWindows else { return true }
            guard let key = self.automaticKey(pid) else { return true }
            guard self.draggedTab == nil, !self.isGroupingApps else { return false }
            var pids: Set<pid_t> = [pid]
            if case .rule(let id) = key, let rule = self.appRules.first(where: { $0.id == id }) {
                for bundleID in rule.apps.keys where self.excludedApps[bundleID] == nil {
                    pids.formUnion(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).map(\.processIdentifier))
                }
            }
            let members = self.accessibility.visibleWindows(forPIDs: pids).filter {
                !$0.originallyMinimized && self.accessibility.canManage($0)
            }
            // Ignore notifications for sheets, dialogs and other nonstandard windows.
            let notified = created.compactMap { element in
                members.first { CFEqual(element, $0.element) }
            }
            let newMembers = launched && notified.isEmpty ? members.filter { $0.pid == pid } : notified
            guard !newMembers.isEmpty else { return false }
            if members.count > 1 {
                self.groupAppWindows(members, key: key, created: newMembers)
            }
            return launched || newMembers.count >= created.count
        }
    }

    private func groupAppWindows(_ members: [ManagedWindow], key: GroupingKey, created: [ManagedWindow]? = nil) {
        guard let app = members.first else { return }
        let available = members.filter { member in
            group(containing: member) == nil && !recoveryWindows.contains { $0.isSame(as: member) }
        }
        guard let front = available.first else { return }
        let createdIDs = created?.map(\.id) ?? []
        let order = WindowGeometry.tabOrder(frontToBack: available.map(\.id), createdInOrder: createdIDs)
        let byID = Dictionary(uniqueKeysWithValues: available.map { ($0.id, $0) })
        let ordered = order.compactMap { byID[$0] }
        let additions = ordered.filter { created == nil || createdIDs.contains($0.id) }
        guard !additions.isEmpty else { return }
        // Preserve manual mixed groups and previously detached windows.
        let destination = members.compactMap { group(containing: $0) }.first { group in
            group.windows.allSatisfy { window in
                switch key {
                case .process(let pid): return window.pid == pid
                case .rule: return automaticKey(window.pid) == key
                }
            }
        }
        if let destination {
            for member in additions { addWithoutActivating(member, to: destination) }
        } else if available.count > 1 {
            var name = app.appName
            if case .rule(let id) = key, let rule = appRules.first(where: { $0.id == id }), !rule.name.isEmpty {
                name = rule.name
            }
            create(ordered, name: name, activating: false, selectedID: front.id)
        }
    }

    func group(containing window: ManagedWindow) -> Ventanica? {
        groups.first { $0.windows.contains { $0.isSame(as: window) } }
    }

    func report(_ message: String) { self.message = message }

    func select(_ window: ManagedWindow, in group: Ventanica) { controllers[group.id]?.select(window.id) }

    func selectTab(_ window: ManagedWindow, in group: Ventanica) {
        guard let member = group.windows.first(where: { $0.id == window.id }) else { return }
        // A manual selection supersedes any workspace switch still restoring
        // other groups, even when the chosen tab has no matching workspace.
        workspaceSelectionRevision += 1
        if workspacesEnabled,
           let index = workspaces.firstIndex(where: { $0.matches(member.tabName) }),
           requestWorkspace(index, from: group, focused: member, preservingOriginSelection: true) {
            return
        }
        controllers[group.id]?.requestSelection(member.id)
    }

    func controller(for groupID: UUID) -> VentanicaWindowController? { controllers[groupID] }

    func beginFrameInteraction() { draggedTab = nil }

    var canActivateFromFrame: Bool {
        draggedTab == nil && Date().timeIntervalSince(lastTabDrop) > 0.3
    }

    func closeEmptyGroup(_ group: Ventanica) {
        if group.windows.isEmpty { removeFrame(group) }
    }

    func chooseRuleColor(_ rule: TabRenameRule) {
        colorPicker.showRule(rule) { [weak self] color in
            guard let self, let index = self.renameRules.firstIndex(where: { $0.id == rule.id }),
                  let value = RuleColor(color) else { return }
            self.renameRules[index].color = value
        }
    }

    func dismissRuleColor(_ id: UUID) {
        colorPicker.dismissRule(id)
    }

    func chooseColor(for group: Ventanica, tab: ManagedWindow? = nil) {
        guard groups.contains(where: { $0.id == group.id }) else { return }
        colorPicker.show(for: group, tab: tab)
    }

    func resetColor(for group: Ventanica, tab: ManagedWindow? = nil) {
        colorPicker.reset(for: group, tab: tab)
    }

    func rename(_ member: ManagedWindow, in group: Ventanica) {
        guard let name = TabRenamePrompt.name(for: member),
              groups.contains(where: { $0.id == group.id }),
              let index = group.windows.firstIndex(where: { $0.id == member.id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        group.windows[index].customName = trimmed.isEmpty ? nil : trimmed
        controllers[group.id]?.refreshTitle()
    }

    func show(_ group: Ventanica) {
        controllers[group.id]?.present()
    }

    func detach(_ member: ManagedWindow, from group: Ventanica) {
        controllers[group.id]?.pauseSynchronization()
        defer { controllers[group.id]?.resumeSynchronization() }
        guard accessibility.restore(member) else {
            report("No se ha podido restaurar \(member.appName). Vuelve a intentarlo cuando la app responda.")
            return
        }
        group.windows.removeAll { $0.id == member.id }
        if group.windows.isEmpty { removeFrame(group) }
        else if group.selectedID == member.id, let first = group.windows.first { select(first, in: group) }
    }

    func dissolve(_ group: Ventanica) {
        controllers[group.id]?.pauseSynchronization()
        defer { controllers[group.id]?.resumeSynchronization() }
        let failed = group.windows.filter { !accessibility.restore($0) }
        if failed.isEmpty { removeFrame(group) }
        else {
            group.windows = failed
            group.selectedID = failed[0].id
            report("Quedan ventanas por restaurar. Comprueba Accesibilidad y vuelve a pulsar Separar todas.")
        }
    }

    func dissolveAll() { for group in groups { dissolve(group) } }

    func recoverWindows() {
        recoveryWindows = recoveryWindows.filter { !accessibility.restore($0) }
        if recoveryWindows.isEmpty { message = nil }
    }

    func prepareToQuit() -> Bool {
        tabDragging.cancel()
        dissolveAll()
        recoverWindows()
        guard groups.isEmpty, recoveryWindows.isEmpty else { return false }
        shortcuts.stop()
        creationMonitor.stop()
        timer?.invalidate()
        timer = nil
        dragMonitor?.stop()
        stopWindowInteractionMonitor()
        presentation.dismiss()
        return true
    }

    private func removeFrame(_ group: Ventanica) {
        colorPicker.dismiss(for: group)
        controllers.removeValue(forKey: group.id)?.closeFrame()
        groups.removeAll { $0.id == group.id }
        if groups.isEmpty { shortcuts.stop() }
    }

    private func updateShortcuts() {
        guard tabShortcutsEnabled || workspacesEnabled, hasAccess, !groups.isEmpty else { shortcuts.stop(); return }
        shortcuts.start { [weak self] index in
            guard let self, self.hasAccess, self.draggedTab == nil, NSEvent.pressedMouseButtons == 0,
                  NSApp.modalWindow == nil, !NSApp.isActive else { return false }
            // Resolve the actual focused window, including apps with windows in
            // several groups. requestSelection defers activation until after the tap.
            let candidates = self.workspacesEnabled ? self.groups : self.groups.filter { $0.windows.indices.contains(index) }
            guard let focused = self.accessibility.focusedWindow(in: candidates.flatMap(\.windows)),
                  let group = self.group(containing: focused),
                  let controller = self.controllers[group.id] else { return false }
            if self.workspacesEnabled {
                return self.requestWorkspace(index, from: group, focused: focused)
            }
            controller.requestSelection(group.windows[index].id)
            return true
        }
    }

    private func requestWorkspace(_ index: Int, from origin: Ventanica, focused: ManagedWindow,
                                  preservingOriginSelection: Bool = false) -> Bool {
        guard workspaces.indices.contains(index) else { return false }
        let workspace = workspaces[index]
        let matches = WorkspaceSelection.matches(workspace, in: groups)
        guard !matches.isEmpty else { return false }
        workspaceSelectionRevision += 1
        let revision = workspaceSelectionRevision
        // Defer all AX writes until after the event tap has consumed the key.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.hasAccess, self.workspacesEnabled, self.draggedTab == nil,
                  self.workspaceSelectionRevision == revision,
                  self.workspaces.indices.contains(index), self.workspaces[index] == workspace else { return }
            let batch = DispatchGroup()
            for match in matches where match.groupID != origin.id {
                guard let controller = self.controllers[match.groupID] else { continue }
                batch.enter()
                controller.selectForWorkspace(match.windowID, activating: false) { batch.leave() }
            }
            // A group can still be finishing its minimization. Wait for those
            // restorations too, then return focus only for the latest request.
            batch.notify(queue: .main) { [weak self] in
                guard let self, self.hasAccess, self.workspacesEnabled,
                      !NSApp.isActive || preservingOriginSelection,
                      self.draggedTab == nil, self.workspaceSelectionRevision == revision else { return }
                // A manual click may choose a later matching tab in this group.
                // Keep that exact tab while the other groups use their first match.
                let target = preservingOriginSelection ? focused.id
                    : matches.first { $0.groupID == origin.id }?.windowID ?? focused.id
                self.controllers[origin.id]?.selectForWorkspace(target, activating: true)
            }
        }
        return true
    }

    private func startWindowInteractionMonitor() {
        guard windowInteractionMonitor == nil else { return }
        // Mouse input wakes geometry tracking without a permanent display loop.
        // Click completion still reconciles focus even without an AX notice.
        windowInteractionMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.hasAccess,
                      let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
                for group in self.groups where group.windows.contains(where: { $0.pid == pid }) {
                    if event.type == .leftMouseUp {
                        self.controllers[group.id]?.scheduleFocusReconciliation()
                    } else {
                        self.controllers[group.id]?.nativeInteractionBegan()
                    }
                }
            }
        }
    }

    private func stopWindowInteractionMonitor() {
        if let windowInteractionMonitor { NSEvent.removeMonitor(windowInteractionMonitor) }
        windowInteractionMonitor = nil
    }

    private func poll() {
        let trusted = accessibility.isTrusted
        if trusted != hasAccess {
            hasAccess = trusted
            updateShortcuts()
            updateCreationMonitor()
            if trusted {
                dragMonitor?.start()
                startWindowInteractionMonitor()
            }
            else {
                closureTracker = WindowClosureTracker<CGWindowID>()
                dragMonitor?.stop()
                stopWindowInteractionMonitor()
                if !groups.isEmpty { report("Se ha retirado el permiso de Accesibilidad. Actívalo de nuevo para recuperar las ventanas agrupadas.") }
            }
        }
        guard trusted else { return }
        // Keep synchronous health queries out of drag/resize tracking entirely.
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let members = groups.flatMap(\.windows)
        let missing = accessibility.missingWindows(members)
        // Some apps don't deliver a usable destruction event. Recheck only
        // missing members, without increasing the polling rate at idle.
        for member in members where missing.contains(member.id) {
            verifyClosure(of: member, requiresApplicationCheck: true)
        }
        let closedWindows = closureTracker.confirmed(missing: missing)
        for group in groups {
            reconcile(group, closedWindows: closedWindows)
        }
    }

    @ObservationIgnored private var pendingClosureChecks = Set<pid_t>()

    // Coalesce main/focused-window events across groups belonging to the same app.
    func checkClosedWindows(in pid: pid_t) {
        guard pendingClosureChecks.insert(pid).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) { [weak self] in
            guard let self else { return }
            self.pendingClosureChecks.remove(pid)
            guard NSEvent.pressedMouseButtons == 0, self.accessibility.isTrusted,
                  let windows = self.accessibility.applicationWindows(pid) else { return }
            for group in self.groups {
                for member in group.windows where member.pid == pid {
                    guard !windows.contains(where: { CFEqual($0, member.element) }) else { continue }
                    self.verifyClosure(of: member, requiresApplicationCheck: true, retry: true)
                }
            }
        }
    }

    func verifyClosure(of member: ManagedWindow, requiresApplicationCheck: Bool = false, retry: Bool = false) {
        // WindowServer can retain the window during its closing animation.
        // These retries must never advance the regular missing-window counter.
        Task { @MainActor [weak self] in
            for delay in requiresApplicationCheck && !retry ? [120] : [30, 80, 160, 350] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard let self, self.accessibility.isTrusted,
                      let group = self.group(containing: member),
                      group.windows.contains(where: { $0.id == member.id && $0.isSame(as: member) }) else { return }
                guard NSEvent.pressedMouseButtons == 0,
                      self.accessibility.missingWindows([member]).contains(member.id) else { continue }
                if requiresApplicationCheck && !self.accessibility.absentFromApplication(member) { return }
                self.reconcile(group, closedWindows: [member.id])
                return
            }
        }
    }

    private func reconcile(_ group: Ventanica, closedWindows: Set<CGWindowID>) {
        group.windows.removeAll { closedWindows.contains($0.id) }
        guard !group.windows.isEmpty else { removeFrame(group); return }
        if group.selected == nil, let first = group.windows.first { select(first, in: group) }
        controllers[group.id]?.followSelectedWindow()
    }

    private enum Destination {
        case window(ManagedWindow)
        case group(Ventanica, CGRect)
        var frame: CGRect {
            switch self { case .window(let window): window.originalFrame; case .group(_, let frame): frame }
        }
        var adding: Bool { if case .group = self { true } else { false } }
    }

    private func destination(for source: ManagedWindow, at point: CGPoint) -> Destination? {
        guard let hitID = accessibility.topWindowID(at: point, excluding: source.id) else { return nil }
        // The header is a real window too. Never group through an unrelated window
        // covering a frame, or through our own dashboard.
        for group in groups {
            if let window = controllers[group.id]?.window, window.windowNumber == Int(hitID), !window.isMiniaturized {
                return .group(group, controllers[group.id]?.groupFrame ?? window.frame)
            }
        }
        let visible = accessibility.visibleWindows(at: point, excluding: source.id, firstOnly: true)
        if let target = visible.first, target.id == hitID {
            if let existing = group(containing: target), let frame = controllers[existing.id]?.groupFrame {
                return .group(existing, frame)
            }
            return .window(target)
        }
        return nil
    }

    private func hover(_ source: ManagedWindow?, at point: CGPoint) {
        guard let source, let destination = destination(for: source, at: point) else {
            presentation.hideHighlight()
            return
        }
        presentation.showHighlight(frame: destination.frame, adding: destination.adding)
    }

    private func drop(_ source: ManagedWindow, at point: CGPoint) {
        guard let destination = destination(for: source, at: point) else { return }
        presentation.dismiss()
        switch destination {
        case .window(let target):
            create([target, source])
        case .group(let group, _):
            add(source, to: group)
        }
    }

    private func validate(_ windows: [ManagedWindow]) -> Bool {
        guard accessibility.isTrusted else { requestAccess(); return false }
        guard windows.allSatisfy({ accessibility.isAlive($0) && accessibility.canManage($0) }) else {
            report("Una de las ventanas no permite moverse o redimensionarse. Usa ventanas normales, fuera de pantalla completa, y cierra sus diálogos.")
            return false
        }
        return true
    }

    private func create(_ windows: [ManagedWindow], name: String? = nil, activating: Bool = true,
                        selectedID: CGWindowID? = nil) {
        guard windows.count >= 2, windows.allSatisfy({ group(containing: $0) == nil }), validate(windows) else { return }
        let anchor = windows[0].originalFrame
        let initial = WindowGeometry.enclosing(anchor)
        let screens = NSScreen.screens
        let screen = WindowGeometry.screenIndex(for: anchor, in: screens.map(\.frame)).map { screens[$0] }
        let frame = screen.map { WindowGeometry.clamped(initial, to: $0.visibleFrame) } ?? initial
        let content = WindowGeometry.content(in: frame)
        for member in windows {
            guard accessibility.setFrame(content, member) else {
                let failures = windows.filter { !accessibility.restore($0) }
                recoveryWindows.append(contentsOf: failures)
                report(failures.isEmpty ? "Esta app no ha aceptado la agrupación. Se han restaurado las ventanas." : "No se ha podido completar la agrupación ni restaurar todas las ventanas. Comprueba Accesibilidad.")
                return
            }
        }
        counter += 1
        let group = Ventanica(windows: windows.map(namedWindow), name: name ?? "Grupico \(counter)")
        if let selectedID { group.selectedID = selectedID }
        let controller = VentanicaWindowController(group: group, frame: frame, store: self)
        groups.append(group)
        controllers[group.id] = controller
        updateShortcuts()
        controller.present(activating: activating)
    }

    private func addWithoutActivating(_ member: ManagedWindow, to group: Ventanica) {
        guard let controller = controllers[group.id], self.group(containing: member) == nil,
              validate([member]) else { return }
        controller.pauseSynchronization()
        defer { controller.resumeSynchronization() }
        guard accessibility.setFrame(WindowGeometry.content(in: controller.groupFrame), member) else {
            if !accessibility.restore(member) { recoveryWindows.append(member) }
            report("No se ha podido añadir la ventana de \(member.appName). Comprueba que la app responde.")
            return
        }
        group.windows.append(namedWindow(member))
        controller.reconcileMembership()
    }

    private func add(_ member: ManagedWindow, to group: Ventanica) {
        guard groups.contains(where: { $0.id == group.id }), self.group(containing: member) == nil, validate([member]) else { return }
        group.windows.append(namedWindow(member))
        select(member, in: group)
        if group.selectedID != member.id {
            group.windows.removeAll { $0.id == member.id }
            if !accessibility.restore(member) { recoveryWindows.append(member) }
        }
    }
}
