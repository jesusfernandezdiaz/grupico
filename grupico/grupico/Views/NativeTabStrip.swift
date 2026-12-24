import AppKit
import SwiftUI

struct NativeTabStrip: NSViewRepresentable {
    @AppStorage("showTabCloseButton") private var showCloseButton = true
    @AppStorage("showTabIcon") private var showTabIcon = true
    @AppStorage("showTabBadge") private var showTabBadge = true
    let group: Ventanica
    let windows: [ManagedWindow]
    let selectedID: CGWindowID
    let tint: NSColor?
    let workspaces: [WorkspaceDefinition]
    let store: WorkspaceStore

    func makeNSView(context: Context) -> NativeTabStripView {
        NativeTabStripView(group: group, store: store)
    }

    func updateNSView(_ view: NativeTabStripView, context: Context) {
        view.configure(windows: windows, selectedID: selectedID, tint: tint,
                       controls: TabControls(icon: showTabIcon, closeButton: showCloseButton, badge: showTabBadge),
                       workspaces: workspaces)
    }
}

@MainActor
final class NativeTabStripView: NSView {
    let group: Ventanica
    weak var store: WorkspaceStore?
    private let scrollView = NSScrollView()
    private let document = TabStripDocumentView()
    private var cells: [CGWindowID: NativeTabCell] = [:]
    private var members: [ManagedWindow] = []
    private var exiting = Set<CGWindowID>()
    private var gapIndex: Int?
    private var gapFrame: CGRect?
    private var gapWidth: CGFloat = 0
    private var stripWidth: CGFloat = 0
    private var layoutFrames: [CGRect] = []
    private var workspaces: [WorkspaceDefinition] = []

    override var isFlipped: Bool { true }

    init(group: Ventanica, store: WorkspaceStore) {
        self.group = group
        self.store = store
        super.init(frame: .zero)
        scrollView.drawsBackground = false
        scrollView.contentView.drawsBackground = false
        scrollView.autoresizingMask = [.width, .height]
        scrollView.borderType = .noBorder
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.horizontalScrollElasticity = .allowed
        scrollView.verticalScrollElasticity = .none
        scrollView.documentView = document
        document.wantsLayer = true
        addSubview(scrollView)
        store.tabDragging.register(self)
    }

    required init?(coder: NSCoder) { fatalError("Use init(group:store:)") }

    override func layout() {
        super.layout()
        if scrollView.frame != bounds {
            scrollView.frame = bounds
            relayout(animated: false)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        if changed {
            scrollView.frame = bounds
            relayout(animated: false)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let panel = window as? VentanicaPanel else { return }
        panel.configureHeaderDragging { [weak self, weak panel] point in
            guard let self, self.window === panel, self.store?.tabDragging.activeWindowID == nil else { return false }
            guard !self.scrollView.contentView.bounds.isEmpty, !self.cells.isEmpty else { return false }
            // Both the entrance animation and horizontal scrolling move the
            // document relative to the window. Convert at hit-test time.
            let local = self.document.convert(point, from: nil)
            return self.cells.values.allSatisfy { !$0.frame.isEmpty && !$0.frame.contains(local) }
        }
    }

    private(set) var controls = TabControls(icon: true, closeButton: true)

    func configure(windows: [ManagedWindow], selectedID: CGWindowID, tint: NSColor?, controls: TabControls,
                   workspaces: [WorkspaceDefinition]) {
        self.controls = controls
        self.workspaces = workspaces
        let previousIDs = members.map(\.id)
        let previousWidths = orderedCells.map(\.preferredWidth)
        // The panel handles the last tab and the initial group as one slide.
        guard !windows.isEmpty else { return }
        let animate = window?.isVisible == true && !previousIDs.isEmpty
            && store?.tabDragging.activeWindowID == nil
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        var entering: [NativeTabCell] = []
        let ids = Set(windows.map(\.id))
        var displayed = windows
        for (index, old) in members.enumerated() where !ids.contains(old.id) {
            guard let cell = cells[old.id] else { continue }
            guard animate else {
                exiting.remove(old.id)
                cells.removeValue(forKey: old.id)?.removeFromSuperview()
                continue
            }
            // Keep the slot until the tab has slid below the clipping edge.
            displayed.insert(old, at: min(index, displayed.count))
            if exiting.insert(old.id).inserted {
                cell.slide(entering: false) { [weak self, weak cell] in
                    guard let self, self.exiting.remove(old.id) != nil,
                          self.cells[old.id] === cell else { return }
                    self.cells.removeValue(forKey: old.id)?.removeFromSuperview()
                    self.members.removeAll { $0.id == old.id }
                    self.relayout(animated: false)
                }
            }
        }
        members = displayed
        for member in windows where member.id != store?.tabDragging.activeWindowID {
            if let cell = cells[member.id] {
                if exiting.remove(member.id) != nil { entering.append(cell) }
                cell.configure(member: member, selected: selectedID == member.id, tint: member.effectiveTabColor ?? tint)
            } else if let store {
                let cell = NativeTabCell(member: member, selected: selectedID == member.id, tint: member.effectiveTabColor ?? tint,
                                         strip: self, store: store)
                cells[member.id] = cell
                document.addSubview(cell)
                if animate { entering.append(cell) }
            }
        }
        // AppKit subview order controls both painting and mouse targeting.
        // Earlier tabs cover later ones; selection always comes to the front.
        for cell in orderedCells.reversed() {
            document.addSubview(cell, positioned: .above, relativeTo: nil)
        }
        if let active = cells[selectedID] {
            document.addSubview(active, positioned: .above, relativeTo: nil)
        }
        // Avoid cancelling a running gap animation on an unrelated SwiftUI update.
        if previousIDs != members.map(\.id) || previousWidths != orderedCells.map(\.preferredWidth) {
            relayout(animated: false)
        }
        for cell in entering { cell.slide(entering: true) }
    }

    private var orderedCells: [NativeTabCell] { members.compactMap { cells[$0.id] } }

    func workspaceName(for member: ManagedWindow) -> String? {
        WorkspaceDefinition.match(member.tabName, workspaces: workspaces)?.displayName
    }

    func lift(_ id: CGWindowID) -> NativeTabCell? {
        let cell = cells.removeValue(forKey: id)
        cell?.removeFromSuperview()
        return cell
    }

    func adopt(_ cell: NativeTabCell) {
        // Replace the gap in one layout pass so scrolling keeps its offset.
        gapIndex = nil
        gapWidth = 0
        cell.removeFromSuperview()
        cell.strip = self
        cell.autoresizingMask = []
        cells[cell.member.id] = cell
        document.addSubview(cell)
        configure(windows: group.windows, selectedID: group.selectedID, tint: group.tintColor,
                  controls: controls, workspaces: store?.workspaces ?? workspaces)
        relayout(animated: false)
    }

    func showGap(at index: Int?, width: CGFloat, animated: Bool = true) {
        guard gapIndex != index || gapWidth != width else { return }
        gapIndex = index
        gapWidth = width
        relayout(animated: animated)
    }

    var gapOnScreen: CGRect? {
        guard let window, let gapFrame else { return nil }
        return window.convertToScreen(document.convert(gapFrame, to: nil))
    }

    func documentX(at screenPoint: CGPoint) -> CGFloat {
        guard let window else { return screenPoint.x }
        return document.convert(window.convertPoint(fromScreen: screenPoint), from: nil).x
    }

    func insertionPoint(at screenPointer: CGPoint, preview: CGRect?, order: inout TabStripLayout.DragOrder) -> (index: Int, point: TabInsertionPoint) {
        guard let window else { return (0, .end) }
        let x = documentX(at: screenPointer)
        let index: Int
        if let preview, let gapIndex {
            let local = document.convert(window.convertFromScreen(preview), from: nil)
            index = order.index(pointerX: x, dragged: local, frames: layoutFrames, current: gapIndex)
        } else {
            index = TabStripLayout.insertionIndex(pointerX: x, frames: layoutFrames, current: gapIndex)
            order = TabStripLayout.DragOrder(pointerX: x)
        }
        let cells = orderedCells
        return (index, index < cells.count ? .before(cells[index].member.id) : .end)
    }

    func scrollToward(_ screenPoint: CGPoint, distance: CGFloat) {
        guard let window else { return }
        let clip = scrollView.contentView
        let local = clip.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        let relativeX = local.x - clip.bounds.minX
        let delta: CGFloat = relativeX < 24 ? -distance : (relativeX > clip.bounds.width - 24 ? distance : 0)
        let x = min(max(0, clip.bounds.minX + delta), max(0, document.frame.width - clip.bounds.width))
        guard x != clip.bounds.minX else { return }
        clip.scroll(to: CGPoint(x: x, y: 0))
        scrollView.reflectScrolledClipView(clip)
    }

    private func relayout(animated: Bool) {
        let cells = orderedCells
        // Keep the panel's requested width independent of its current cap so
        // tabs expand again when the window grows. Fit the drag slot as a tab.
        var preferred = cells.map(\.preferredWidth)
        let slot = gapIndex.map { min($0, preferred.count) }
        if let slot { preferred.insert(gapWidth, at: slot) }
        let naturalWidth = TabStripLayout.frames(widths: preferred, gapIndex: nil, gapWidth: 0).width
        let available = scrollView.contentSize.width
        var widths = available > 0 ? TabStripLayout.fittedWidths(preferred, available: available) : preferred
        let fittedGap = slot.map { widths.remove(at: $0) } ?? 0
        let plan = TabStripLayout.frames(widths: widths, gapIndex: slot, gapWidth: fittedGap)
        layoutFrames = plan.tabs
        gapFrame = plan.gap
        if stripWidth != naturalWidth {
            stripWidth = naturalWidth
            // Resize outside SwiftUI layout and ignore superseded drag gaps.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil, self.stripWidth == naturalWidth else { return }
                self.store?.controller(for: self.group.id)?.setStripWidth(naturalWidth)
            }
        }
        document.setFrameSize(NSSize(width: max(scrollView.contentSize.width, plan.width), height: 28))
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated && window != nil ? 0.30 : 0
            context.allowsImplicitAnimation = true
            for (cell, frame) in zip(cells, plan.tabs) {
                if !animated { cell.layer?.removeAllAnimations() }
                cell.setFrameSize(frame.size)
                if animated { cell.animator().setFrameOrigin(frame.origin) }
                else { cell.setFrameOrigin(frame.origin) }
            }
        }
    }
}

@MainActor
private final class TabStripDocumentView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
final class NativeTabCell: NSView {
    private(set) var member: ManagedWindow
    weak var strip: NativeTabStripView?
    private let hosting: FrameHostingView<VentanicaTabView>
    private var selected: Bool
    private var tint: NSColor?
    private var workspaceName: String?
    private var renderedGroupID: UUID
    var isLifted = false { didSet { needsDisplay = true } }
    private var controls: TabControls
    private var nameEditor: TabNameEditor?
    var preferredWidth: CGFloat { Self.preferredWidth(for: member, controls: controls, workspaceName: workspaceName) }

    static func preferredWidth(for member: ManagedWindow, controls: TabControls, workspaceName: String? = nil) -> CGFloat {
        let text = (member.tabName + (workspaceName.map { "    \($0)" } ?? "")) as NSString
        let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let width = text.size(withAttributes: [.font: font]).width
        return TabStripLayout.tabWidth(textWidth: width, controls: controls, badge: member.dockBadge)
    }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { true }

    init(member: ManagedWindow, selected: Bool, tint: NSColor?, strip: NativeTabStripView, store: WorkspaceStore) {
        self.member = member
        self.selected = selected
        self.tint = tint
        let workspaceName = strip.workspaceName(for: member)
        self.workspaceName = workspaceName
        controls = strip.controls
        renderedGroupID = strip.group.id
        self.strip = strip
        hosting = FrameHostingView(rootView: VentanicaTabView(controls: strip.controls, member: member, selected: selected,
                                                             tint: tint, workspaceName: workspaceName, group: strip.group, store: store))
        super.init(frame: .zero)
        wantsLayer = true
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        hosting.safeAreaRegions = []
        hosting.autoresizingMask = [.width, .height]
        addSubview(hosting)
        refreshContent()
    }

    required init?(coder: NSCoder) { fatalError("Use init(member:selected:tint:strip:store:)") }

    func configure(member: ManagedWindow, selected: Bool, tint: NSColor?) {
        guard let strip else { return }
        let workspaceName = strip.workspaceName(for: member)
        let changed = self.member.title != member.title || self.member.customName != member.customName
            || self.member.automaticRule != member.automaticRule
            || self.member.dockBadge != member.dockBadge
            || self.selected != selected || self.tint != tint || renderedGroupID != strip.group.id
            || controls != strip.controls
            || self.workspaceName != workspaceName
        self.member = member
        self.selected = selected
        self.tint = tint
        self.workspaceName = workspaceName
        controls = strip.controls
        renderedGroupID = strip.group.id
        guard changed else { return }
        nameEditor?.font = .systemFont(ofSize: 12, weight: selected ? .semibold : .regular)
        refreshContent()
        needsLayout = true
    }

    private func refreshContent() {
        guard let strip, let store = strip.store else { return }
        hosting.rootView = VentanicaTabView(controls: strip.controls, member: member, selected: selected,
                                          tint: tint, workspaceName: workspaceName, group: strip.group, store: store,
                                          isEditing: nameEditor != nil, onRename: { [weak self] in self?.renameTab() })
    }

    private var slidingOut = false

    func slide(entering: Bool, completion: @escaping @MainActor () -> Void = {}) {
        if !entering { nameEditor?.finish(commit: false) }
        slidingOut = !entering
        hosting.setFrameSize(bounds.size)
        TabSlide.run(hosting, entering: entering, completion: completion)
    }

    override func layout() {
        super.layout()
        hosting.setFrameSize(bounds.size)
        guard let nameEditor else { return }
        let badgeInset = TabStripLayout.badgeInset(for: controls.badge ? member.dockBadge : nil, tabWidth: bounds.width)
        let hasIcon = controls.icon && member.icon != nil && bounds.width - badgeInset >= 88
        let leading = TabStripLayout.leadingInset + (hasIcon ? TabStripLayout.iconSize + TabStripLayout.iconSpacing : 0)
        let trailing = TabStripLayout.trailingInset
            + badgeInset
            + (TabStripLayout.showsCloseButton(width: bounds.width, controls: controls)
                ? TabStripLayout.closeSize + TabStripLayout.closeSpacing : 0)
        nameEditor.frame = CGRect(x: leading, y: (bounds.height - 18) / 2,
                                  width: max(1, bounds.width - leading - trailing), height: 18)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { nameEditor?.finish(commit: false) }
        super.viewWillMove(toWindow: newWindow)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard !slidingOut, bounds.contains(local) else { return nil }
        let inside = BrowserTabShape().path(in: bounds).contains(local)
        guard inside else { return nil }
        if let nameEditor, nameEditor.frame.contains(local) { return super.hitTest(point) }
        if let event = NSApp.currentEvent,
           event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            return self
        }
        guard TabStripLayout.hitsCloseButton(local, in: bounds, controls: controls) else { return self }
        return super.hitTest(point)
    }

    override func rightMouseDown(with event: NSEvent) {
        showTabMenu(event)
    }

    private static func menuTitle(_ title: String) -> String {
        let line = title.split(whereSeparator: { $0.isNewline }).joined(separator: " ")
        let font = NSFont.menuFont(ofSize: 0)
        func fits(_ text: String) -> Bool {
            (text as NSString).size(withAttributes: [.font: font]).width <= 300
        }
        guard !fits(line) else { return line }

        var low = 0
        var high = line.count
        while low < high {
            let mid = (low + high + 1) / 2
            if fits(String(line.prefix(mid)) + "…") {
                low = mid
            } else {
                high = mid - 1
            }
        }
        return String(line.prefix(low)) + "…"
    }

    private func showTabMenu(_ event: NSEvent) {
        guard let panel = window as? VentanicaPanel, let strip, let store = strip.store else { return }
        let point = panel.convertPoint(toScreen: event.locationInWindow)
        let order = store.accessibility.frontToBackWindowIDs()
        let selected = strip.group.selectedID
        // Only lower a raised header. Never raise a background group for a menu.
        if let headerIndex = order.firstIndex(of: CGWindowID(panel.windowNumber)),
           let selectedIndex = order.firstIndex(of: selected), headerIndex < selectedIndex {
            panel.showHeader(behind: selected)
        }
        let title = Self.menuTitle(member.label)
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        menu.addItem(withTitle: title, action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(withTitle: "Renombrar…", action: #selector(renameTabFromMenu), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Color de la pestaña…", action: #selector(chooseTabColor), keyEquivalent: "").target = self
        if member.tabColor != nil {
            menu.addItem(withTitle: "Usar color del grupo", action: #selector(resetTabColor), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Liberar ventana", action: #selector(detachTab), keyEquivalent: "").target = self
        menu.addItem(.separator())
        let options = NSMenu(title: "Grupo")
        options.autoenablesItems = false
        options.addItem(withTitle: "Elegir color…", action: #selector(chooseGroupColor), keyEquivalent: "").target = self
        if strip.group.tintColor != nil {
            options.addItem(withTitle: "Restablecer color", action: #selector(resetGroupColor), keyEquivalent: "").target = self
        }
        options.addItem(.separator())
        options.addItem(withTitle: "Separar todas las ventanas", action: #selector(dissolveGroup), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Grupo", action: nil, keyEquivalent: "").submenu = options
        // Track the menu in screen coordinates without ordering the hosting panel.
        menu.popUp(positioning: nil, at: point, in: nil)
    }

    @objc private func chooseTabColor() {
        guard let strip else { return }
        strip.store?.chooseColor(for: strip.group, tab: member)
    }

    @objc private func resetTabColor() {
        guard let strip else { return }
        strip.store?.resetColor(for: strip.group, tab: member)
    }

    @objc private func chooseGroupColor() {
        guard let strip else { return }
        strip.store?.chooseColor(for: strip.group)
    }

    @objc private func resetGroupColor() {
        guard let strip else { return }
        strip.store?.resetColor(for: strip.group)
    }

    @objc private func dissolveGroup() {
        guard let strip else { return }
        strip.store?.dissolve(strip.group)
    }

    @objc private func renameTabFromMenu() {
        // Let menu tracking restore its focus before the field takes it.
        DispatchQueue.main.async { [weak self] in self?.renameTab() }
    }

    private func renameTab() {
        guard nameEditor == nil, !slidingOut, let panel = window as? VentanicaPanel,
              let strip, let store = strip.store else { return }
        store.cancelWorkspaceSynchronization()
        let editor = TabNameEditor(name: member.tabName, placeholder: member.defaultTabName) { [weak self, weak store, weak strip] name in
            guard let self else { return }
            self.nameEditor = nil
            self.refreshContent()
            if let name, let strip { store?.rename(self.member, in: strip.group, to: name) }
        }
        nameEditor = editor
        editor.font = .systemFont(ofSize: 12, weight: selected ? .semibold : .regular)
        addSubview(editor)
        refreshContent()
        needsLayout = true
        layoutSubtreeIfNeeded()
        scrollToVisible(editor.frame)
        panel.beginInlineEditing(editor)
    }

    @objc private func detachTab() {
        guard let strip else { return }
        strip.store?.detach(member, from: strip.group)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            showTabMenu(event)
            return
        }
        NSApp.preventWindowOrdering()
        if event.clickCount == 2 {
            renameTab()
            return
        }
        guard let strip, let store = strip.store, let window else { return }
        let origin = window.convertPoint(toScreen: event.locationInWindow)
        // Do not select or lift the tab until the gesture is known. A regular
        // click still selects it; a drag never creates a pasteboard preview.
        while let next = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown],
                                        until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            if next.type == .leftMouseUp {
                // Tab selection owns activation, including deferred workspace
                // switches. Do not also activate the group's previous tab when
                // the panel finishes dispatching this mouse sequence.
                (window as? VentanicaPanel)?.suppressActivationForMouseSequence()
                store.selectTab(member, in: strip.group)
                return
            }
            if next.type == .keyDown, next.keyCode == 53 { return }
            let point = NSEvent.mouseLocation
            if next.type == .leftMouseDragged, hypot(point.x - origin.x, point.y - origin.y) >= 4 {
                store.tabDragging.track(self, from: strip, mouseDown: origin)
                return
            }
        }
    }
}
