import AppKit
import Observation

@Observable @MainActor
final class WorkspaceStore {
    let loginItem = LoginItem()
    let accessibility = AccessibilityService()
    var groups: [Ventanica] = []
    var hasAccess = false
    private let shortcuts = TabShortcutMonitor()
    private let dockBadges = DockBadgeService()
    @ObservationIgnored private var workspaceSelectionRevision = 0
    @ObservationIgnored private var synchronizingWorkspaceRevision: Int?
    @ObservationIgnored private var lastWorkspaceActivation: WorkspaceSelection?
    var tabShortcutsEnabled = UserDefaults.standard.object(forKey: "tabShortcutsEnabled") as? Bool ?? true {
        didSet {
            guard oldValue != tabShortcutsEnabled else { return }
            UserDefaults.standard.set(tabShortcutsEnabled, forKey: "tabShortcutsEnabled")
            updateShortcuts()
        }
    }
    var workspaces = UserDefaults.standard.data(forKey: "workspaces")
        .flatMap { try? JSONDecoder().decode([WorkspaceDefinition].self, from: $0) } ?? [] {
        didSet {
            cancelWorkspaceSynchronization()
            if let data = try? JSONEncoder().encode(workspaces) {
                UserDefaults.standard.set(data, forKey: "workspaces")
            }
        }
    }
    private let creationMonitor = WindowCreationMonitor()
    private var spaceObserver: NSObjectProtocol?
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
        groupingKey(pid, automatic: true)
    }

    private func groupingKey(_ pid: pid_t, automatic: Bool) -> GroupingKey? {
        let app = NSRunningApplication(processIdentifier: pid)
        return GroupingKey.resolve(pid: pid, bundleID: app?.bundleIdentifier,
                                   rules: automatic ? appRules : [], excluded: excludedApps,
                                   bundlePath: app?.bundleURL?.path)
    }

    var message: String?
    var draggedTab: TabDragPayload?
    @ObservationIgnored var lastTabDrop = Date.distantPast
    @ObservationIgnored lazy var tabDragging = LiveTabDragCoordinator(store: self)
    private(set) var recoveryWindows: [ManagedWindow] = []
    private(set) var isGroupingApps = false
    private var isPreparingToQuit = false
    private var groupingRevision = 0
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
        monitor.mayDrag = { [weak self] window in
            guard let self, !self.isPreparingToQuit else { return false }
            return self.group(containing: window) == nil
        }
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
        guard !isPreparingToQuit else { return }
        guard accessibility.isTrusted else {
            if !automatic { requestAccess() }
            return
        }
        guard !isGroupingApps else { return }
        isGroupingApps = true
        let revision = groupingRevision
        // Let the menu finish tracking before moving any windows. Take one
        // snapshot before the first group changes any window geometry.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            defer { self.isGroupingApps = false }
            guard !self.isPreparingToQuit, self.groupingRevision == revision,
                  !automatic || (self.autoGroupWindows && self.hasAccess) else { return }
            self.groupWindowsByApp(automatic: automatic)
        }
    }

    private struct GroupingCandidate {
        let window: ManagedWindow
        let desktop: UInt64?
    }

    private func groupingCandidates(allSpaces: Bool, forPIDs pids: Set<pid_t>? = nil) -> [GroupingCandidate] {
        let spaces = allSpaces ? WindowSpaces.shared : nil
        return accessibility.visibleWindows(forPIDs: pids, allSpaces: spaces != nil).compactMap { window in
            guard !accessibility.isMinimized(window), accessibility.canManage(window) else { return nil }
            if let spaces {
                guard let desktop = spaces.desktop(window.id) else { return nil }
                return GroupingCandidate(window: window, desktop: desktop)
            }
            return GroupingCandidate(window: window, desktop: nil)
        }
    }

    private func groupWindowsByApp(automatic: Bool) {
        guard accessibility.isTrusted else { return }
        let candidates = groupingCandidates(allSpaces: automatic)
        let batches = DesktopGroupingKey.partition(candidates) { candidate in
            guard let app = groupingKey(candidate.window.pid, automatic: automatic) else { return nil }
            return DesktopGroupingKey(app: app, desktop: candidate.desktop)
        }
        for batch in batches where batch.members.count > 1 {
            groupAppWindows(batch.members.map(\.window), key: batch.key.app)
        }
    }

    private func updateCreationMonitor() {
        guard hasAccess, autoGroupWindows else {
            creationMonitor.stop()
            if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
            spaceObserver = nil
            return
        }
        // If desktop metadata is unavailable, process each desktop when it
        // becomes active. With metadata, startup/creation events already cover
        // every desktop; rescanning on each switch would reattach detached tabs.
        if spaceObserver == nil, WindowSpaces.shared == nil {
            spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.groupAppsInGrupico(automatic: true) }
            }
        }
        // Creation notifications do not include windows already open when
        // monitoring starts. Scan every desktop once, then listen for new windows.
        groupAppsInGrupico(automatic: true)
        creationMonitor.start { [weak self] pid, created, launched in
            guard let self, !self.isPreparingToQuit, self.hasAccess, self.autoGroupWindows else { return true }
            guard let key = self.automaticKey(pid) else { return true }
            guard self.draggedTab == nil, !self.isGroupingApps else { return false }
            var pids: Set<pid_t> = [pid]
            if case .rule(let id) = key, let rule = self.appRules.first(where: { $0.id == id }) {
                for bundleID in rule.apps.keys where self.excludedApps[bundleID] == nil {
                    pids.formUnion(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).map(\.processIdentifier))
                }
            }
            let candidates = self.groupingCandidates(allSpaces: true, forPIDs: pids).filter {
                self.automaticKey($0.window.pid) == key
            }
            let members = candidates.map(\.window)
            // Ignore notifications for sheets, dialogs and other nonstandard windows.
            let notified = created.compactMap { element in
                members.first { CFEqual(element, $0.element) }
            }
            let newMembers = launched && notified.isEmpty ? members.filter { $0.pid == pid } : notified
            guard !newMembers.isEmpty else { return false }
            let batches = DesktopGroupingKey.partition(candidates) { DesktopGroupingKey(app: key, desktop: $0.desktop) }
            for batch in batches {
                let sameDesktop = batch.members.map(\.window)
                let createdHere = newMembers.filter { member in sameDesktop.contains { $0.id == member.id } }
                if sameDesktop.count > 1, !createdHere.isEmpty {
                    self.groupAppWindows(sameDesktop, key: key, created: createdHere)
                }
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
        let memberIDs = Set(members.map(\.id))
        let destination = members.compactMap { group(containing: $0) }.first { group in
            group.windows.allSatisfy { window in
                guard memberIDs.contains(window.id) else { return false }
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
        controllers[group.id]?.requestSelection(member.id)
    }

    func controller(for groupID: UUID) -> VentanicaWindowController? { controllers[groupID] }

    func beginFrameInteraction() {
        cancelWorkspaceSynchronization()
        draggedTab = nil
    }

    var canActivateFromFrame: Bool {
        !isPreparingToQuit && draggedTab == nil && Date().timeIntervalSince(lastTabDrop) > 0.3
    }

    private var isRenamingTab: Bool {
        controllers.values.contains { ($0.window as? VentanicaPanel)?.inlineEditor != nil }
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

    func rename(_ member: ManagedWindow, in group: Ventanica, to name: String) {
        guard groups.contains(where: { $0.id == group.id }),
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
        defer { if !isPreparingToQuit { controllers[group.id]?.resumeSynchronization() } }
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

    func prepareToQuit() {
        guard !isPreparingToQuit else { return }
        isPreparingToQuit = true
        dockBadges.stop()
        groupingRevision += 1
        cancelWorkspaceSynchronization()
        creationMonitor.stop()
        shortcuts.stop()
        dragMonitor?.stop()
        stopWindowInteractionMonitor()
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
        timer?.invalidate()
        timer = nil
        tabDragging.cancel()
        for controller in controllers.values { controller.pauseSynchronization() }
        // Quitting is unconditional. Give restoration a short overall budget
        // and bounded AX calls; failures remain in their current app/desktop.
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(1))
        var attempted = Set<CGWindowID>()
        for window in groups.flatMap(\.windows) + recoveryWindows {
            guard clock.now < deadline else { break }
            if attempted.insert(window.id).inserted {
                _ = accessibility.restore(window, timeout: 0.05)
            }
        }
        for group in groups { removeFrame(group) }
        recoveryWindows.removeAll()
        presentation.dismiss()
    }

    private func removeFrame(_ group: Ventanica) {
        colorPicker.dismiss(for: group)
        controllers.removeValue(forKey: group.id)?.closeFrame()
        groups.removeAll { $0.id == group.id }
        if groups.isEmpty { shortcuts.stop() }
    }

    private func updateShortcuts() {
        guard tabShortcutsEnabled, hasAccess, !groups.isEmpty else { shortcuts.stop(); return }
        shortcuts.start { [weak self] index in
            guard let self, self.hasAccess, self.draggedTab == nil, NSEvent.pressedMouseButtons == 0,
                  NSApp.modalWindow == nil, !NSApp.isActive, !self.isRenamingTab else { return false }
            // Resolve the actual focused window, including apps with windows in
            // several groups. requestSelection defers activation until after the tap.
            let candidates = self.groups.filter { $0.windows.indices.contains(index) }
            guard let focused = self.accessibility.focusedWindow(in: candidates.flatMap(\.windows)),
                  let group = self.group(containing: focused),
                  let controller = self.controllers[group.id] else { return false }
            controller.requestSelection(group.windows[index].id)
            return true
        }
    }

    func cancelWorkspaceSynchronization() {
        workspaceSelectionRevision += 1
        synchronizingWorkspaceRevision = nil
        lastWorkspaceActivation = nil
    }

    var isSynchronizingWorkspaces: Bool { synchronizingWorkspaceRevision != nil }

    func windowDeactivated(in group: Ventanica) {
        guard !isSynchronizingWorkspaces, lastWorkspaceActivation?.groupID == group.id else { return }
        // Returning from an ungrouped window is a new activation, even when
        // this group's selected tab has not changed in the meantime.
        cancelWorkspaceSynchronization()
    }

    func windowActivated(_ window: ManagedWindow, in origin: Ventanica, explicit: Bool = false) {
        guard !isPreparingToQuit, hasAccess, !workspaces.isEmpty, draggedTab == nil,
              origin.selectedID == window.id,
              let member = origin.windows.first(where: { $0.id == window.id }) else { return }
        // AX notifications generated by this batch are consequences of the
        // original activation, not new workspace requests.
        guard explicit || (!isSynchronizingWorkspaces && NSEvent.pressedMouseButtons == 0) else { return }
        let activation = WorkspaceSelection(groupID: origin.id, windowID: member.id)
        guard explicit || lastWorkspaceActivation != activation else { return }
        cancelWorkspaceSynchronization()
        lastWorkspaceActivation = activation
        guard let workspace = WorkspaceDefinition.match(member.tabName, workspaces: workspaces) else { return }
        controllers[origin.id]?.preserveWorkspaceSelection(member.id)
        let matches = WorkspaceSelection.matches(workspace, in: groups).filter { $0.groupID != origin.id }
        guard !matches.isEmpty else { return }
        let revision = workspaceSelectionRevision
        synchronizingWorkspaceRevision = revision
        // The originating tab has already been selected. Defer only the other
        // groups, keeping selection out of the AX notification callback.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard self.hasAccess, self.draggedTab == nil,
                  self.workspaceSelectionRevision == revision, origin.selectedID == member.id else {
                if self.synchronizingWorkspaceRevision == revision { self.synchronizingWorkspaceRevision = nil }
                return
            }
            let batch = DispatchGroup()
            for match in matches {
                guard let controller = self.controllers[match.groupID] else { continue }
                batch.enter()
                controller.selectForWorkspace(match.windowID) { batch.leave() }
            }
            // A group can still be finishing its minimization. Wait for those
            // restorations too, then return focus only for the latest request.
            batch.notify(queue: .main) { [weak self] in
                guard let self else { return }
                defer {
                    if self.synchronizingWorkspaceRevision == revision { self.synchronizingWorkspaceRevision = nil }
                }
                guard self.hasAccess, !NSApp.isActive,
                      self.draggedTab == nil, self.workspaceSelectionRevision == revision else { return }
                // Restore focus without selecting the originating tab again or
                // triggering another synchronization.
                self.controllers[origin.id]?.restoreFocusAfterWorkspace(member.id)
            }
        }
    }

    private func startWindowInteractionMonitor() {
        guard windowInteractionMonitor == nil else { return }
        // Mouse input wakes geometry tracking without a permanent display loop.
        // Click completion still reconciles focus even without an AX notice.
        windowInteractionMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.hasAccess else { return }
                // A desktop-switch shortcut is navigation, not a new tab choice.
                // Mouse-up also covers Dock/app-menu actions whose activation
                // may arrive after the input event itself.
                let desktopNavigation = event.type == .keyDown
                    && event.modifierFlags.contains(.control) && (123...126).contains(event.keyCode)
                if event.type == .leftMouseUp || (event.type == .keyDown && !desktopNavigation) {
                    for controller in self.controllers.values {
                        if controller.window?.isOnActiveSpace == true && controller.window?.isVisible == true {
                            controller.releaseWorkspaceSelectionForUserInput()
                        }
                    }
                }
                guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
                if (event.type == .leftMouseDown || (event.type == .keyDown && !desktopNavigation)), self.isSynchronizingWorkspaces {
                    self.cancelWorkspaceSynchronization()
                }
                guard event.type != .keyDown else { return }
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
        guard !isPreparingToQuit else { return }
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
                dockBadges.stop()
                applyDockBadges([:])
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
        dockBadges.refresh(windows: members) { [weak self] badges in
            guard let self, self.hasAccess, !self.isPreparingToQuit else { return }
            self.applyDockBadges(badges)
        }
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

    func applyDockBadges(_ badges: [pid_t: String]) {
        for group in groups {
            for index in group.windows.indices {
                let badge = badges[group.windows[index].pid]
                if group.windows[index].dockBadge != badge {
                    group.windows[index].dockBadge = badge
                }
            }
        }
    }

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
