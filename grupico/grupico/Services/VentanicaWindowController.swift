import AppKit
import SwiftUI

@MainActor
final class VentanicaWindowController: NSWindowController, NSWindowDelegate {
    let group: Ventanica
    private weak var store: WorkspaceStore?
    private let synchronizer = LiveWindowSynchronizer()
    private let observation = WindowObservation()
    private var serverObservation: WindowServerMonitor.Subscription?
    private var lastDirectGeometryUpdate = Date.distantPast
    private var changingFrame = false
    private var closing = false
    private var selecting = false
    private var synchronizationPaused = false
    private var stack = WindowStack<CGWindowID>()
    private var isGroupMinimized: Bool { panel?.groupMinimized == true }
    private var minimizedMembers = Set<CGWindowID>()
    private var minimizationPending = false
    private var requestedRestore: (id: CGWindowID, activating: Bool, completion: (() -> Void)?)?
    private lazy var displayLoop = FrameUpdateLoop { [weak self] in self?.displayTick() ?? false }
    private var activationObserver: NSObjectProtocol?
    private var lastSubmittedFrame: CGRect?
    private var lastFrameChange = Date.distantPast
    private var needsSettlement = false
    private var contentSize: CGSize
    private var stripWidth: CGFloat
    private var pendingSelection: CGWindowID?
    private var activationScheduled = false
    private var pendingActivation: CGWindowID?
    private var focusReconciliationScheduled = false
    private var workspaceFocus = WorkspaceFocusSelection()
    private var headerInteraction = false
    private var followingNativeWindow = false
    private var nativeGeometryPending = false
    private var lastNativeChange = Date.distantPast
    private var lastObservedNativeFrame: CGRect?
    private var unfittableNativeFrame: CGRect?
    private var layoutRevision = 0

    private var panel: VentanicaPanel? { window as? VentanicaPanel }

    private var contentFrame: CGRect {
        guard let window else { return .zero }
        return WindowGeometry.contentFrame(belowTabPanel: window.frame, size: contentSize)
    }

    var groupFrame: CGRect { WindowGeometry.enclosing(contentFrame) }

    init(group: Ventanica, frame: CGRect, store: WorkspaceStore) {
        self.group = group
        self.store = store
        let content = Self.fittedContentFrame(WindowGeometry.content(in: frame))
        contentSize = content.size
        let controls = TabControls(
            icon: UserDefaults.standard.object(forKey: "showTabIcon") as? Bool ?? true,
            closeButton: UserDefaults.standard.object(forKey: "showTabCloseButton") as? Bool ?? true
        )
        let widths = group.windows.map {
            NativeTabCell.preferredWidth(for: $0, controls: controls,
                                        workspaceName: WorkspaceDefinition.match($0.tabName, workspaces: store.workspaces)?.displayName)
        }
        stripWidth = TabStripLayout.frames(widths: widths, gapIndex: nil, gapWidth: 0).width
        let headerFrame = WindowGeometry.tabPanel(above: content, stripWidth: stripWidth)
        let window = VentanicaPanel(contentRect: headerFrame,
                                    styleMask: VentanicaPanel.frameStyle,
                                    backing: .buffered, defer: false)
        super.init(window: window)
        window.interactionBegan = { [weak self] in
            self?.beginHeaderInteraction()
        }
        window.activationRequested = { [weak self] in self?.requestGroupActivation() }
        window.setFrame(headerFrame, display: false)
        window.title = group.name
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isReleasedWhenClosed = false
        window.isFloatingPanel = false
        window.level = .normal
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.animationBehavior = .none
        window.tabbingMode = .disallowed
        window.delegate = self
        window.installContent(VentanicaFrameView(group: group, store: store))

        observation.minimizationChanged = { [weak self] id, minimized in
            DispatchQueue.main.async { self?.minimizationChanged(id, minimized: minimized) }
        }
        observation.geometryChanged = { [weak self] id in self?.nativeGeometryChanged(id) }
        observation.focusChanged = { [weak self] _ in self?.scheduleFocusReconciliation() }
        observation.titleChanged = { [weak self] id in self?.refreshWindowTitle(id) }
        observation.windowsMayHaveClosed = { [weak self] pid in self?.store?.checkClosedWindows(in: pid) }
        observation.windowDestroyed = { [weak self] id in
            guard let self, let member = self.group.windows.first(where: { $0.id == id }) else { return }
            self.store?.verifyClosure(of: member)
        }
        observation.setWindows(group.windows)
        observeSelectedWindow()

        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.applicationActivated() } }
        startDisplayLoop()
    }

    required init?(coder: NSCoder) { fatalError("Use init(group:frame:store:)") }

    func present(activating: Bool = true) {
        if isGroupMinimized {
            restoreGroup(selecting: group.selectedID)
            return
        }
        if activating {
            select(group.selectedID, bringingGroupForward: true)
        } else {
            reconcileMembership()
            submitLayout()
        }
    }

    func requestSelection(_ id: CGWindowID) {
        workspaceFocus.release()
        store?.cancelWorkspaceSynchronization()
        pendingSelection = id
        DispatchQueue.main.async { [weak self] in
            guard let self, self.pendingSelection == id, !self.closing else { return }
            self.pendingSelection = nil
            guard self.panel?.inlineEditor == nil else { return }
            self.select(id)
        }
    }

    func preserveWorkspaceSelection(_ id: CGWindowID) { workspaceFocus.request(id) }

    func releaseWorkspaceSelectionForUserInput() { workspaceFocus.release() }

    func selectForWorkspace(_ id: CGWindowID, completion: (() -> Void)? = nil) {
        preserveWorkspaceSelection(id)
        pendingSelection = nil
        pendingActivation = nil
        if isGroupMinimized {
            restoreGroup(selecting: id, activating: false, completion: completion)
        } else {
            select(id, activating: false, forceRaise: true)
            completion?()
        }
    }

    func restoreFocusAfterWorkspace(_ id: CGWindowID) {
        guard !closing, !isGroupMinimized, pendingSelection == nil,
              panel?.inlineEditor == nil,
              let store, let selected = group.selected, selected.id == id else { return }
        pendingActivation = NSWorkspace.shared.frontmostApplication?.processIdentifier == selected.pid ? nil : id
        store.accessibility.raise(selected)
        panel?.showHeader(behind: id)
    }

    private func requestGroupActivation() {
        guard !activationScheduled, pendingSelection == nil, !closing else { return }
        activationScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.activationScheduled = false
            guard self.pendingSelection == nil else { return }
            self.activateGroupIfNeeded()
        }
    }

    private func applicationActivated() {
        // NSRunningApplication activation is asynchronous. Finish only the
        // explicit selection that requested it, once the target app is active.
        if let id = pendingActivation, let store,
           let selected = group.selected, selected.id == id,
           NSWorkspace.shared.frontmostApplication?.processIdentifier == selected.pid {
            pendingActivation = nil
            store.accessibility.raise(selected, activating: false)
            panel?.showHeader(behind: selected.id)
        }
        scheduleFocusReconciliation()
    }

    func scheduleFocusReconciliation() {
        guard !closing, !focusReconciliationScheduled else { return }
        focusReconciliationScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.focusReconciliationScheduled = false
            self.reconcileFocusedWindow()
        }
    }

    private func reconcileFocusedWindow() {
        guard !closing, !selecting, !synchronizationPaused, !headerInteraction,
              let store, store.hasAccess, !store.isSynchronizingWorkspaces, store.draggedTab == nil else { return }
        if let selected = group.selected, store.accessibility.isMinimized(selected) {
            minimizeGroup(from: selected.id)
            return
        }
        guard pendingSelection == nil, pendingActivation == nil,
              let window, !window.isMiniaturized, window.isOnActiveSpace else { return }
        guard let focused = store.accessibility.focusedWindow(in: group.windows) else {
            store.windowDeactivated(in: group)
            return
        }
        if let preferredID = workspaceFocus.windowToRestore(selected: group.selectedID, focused: focused.id,
                                                            onActiveDesktop: window.isOnActiveSpace) {
            // Compositor visibility can lag the Space notification. Preserve the
            // choice and retry on the next focus event/health poll, never adopt
            // the old focused tab while its replacement is still arriving.
            guard let preferred = group.selected, preferred.id == preferredID,
                  store.accessibility.windowServerFrame(preferred) != nil else { return }
            // Space arrival can restore an old AX-focused window after our
            // background workspace selection. Reassert that choice without
            // interpreting the automatic focus as a new workspace request.
            pendingActivation = NSWorkspace.shared.frontmostApplication?.processIdentifier == preferred.pid ? nil : preferredID
            store.accessibility.raise(preferred)
            panel?.showHeader(behind: preferredID)
            return
        }
        if focused.id == group.selectedID {
            reorderHeaderBehindFrontGroup(focused)
            store.windowActivated(focused, in: group)
            return
        }
        guard let actual = store.accessibility.windowServerFrame(focused) else { return }
        // A click, Dock action or keyboard shortcut already gave this window
        // focus. Reflect that selection without activating or raising it again.
        pauseSynchronization()
        stack.select(focused.id, among: group.windows.map(\.id), previous: group.selectedID)
        group.selectedID = focused.id
        refreshTitle()
        positionHeader(above: actual)
        if NSEvent.pressedMouseButtons != 0 {
            followingNativeWindow = true
            lastObservedNativeFrame = actual
            lastNativeChange = Date()
        }
        reorderHeaderBehindFrontGroup(focused)
        resumeSynchronization()
        store.windowActivated(focused, in: group)
    }

    private func reorderHeaderBehindFrontGroup(_ focused: ManagedWindow) {
        guard let panel, let store else { return }
        let order = store.accessibility.frontToBackWindowIDs()
        let headerID = CGWindowID(panel.windowNumber)
        guard let anchor = WindowOrder.headerAnchor(in: order, selected: focused.id,
                                                    members: Set(group.windows.map(\.id)), header: headerID),
              !panel.isVisible || !WindowOrder.isImmediatelyBehind(headerID, anchor: anchor, in: order) else { return }
        panel.showHeader(behind: anchor)
    }

    private func activateGroupIfNeeded() {
        guard !closing, !isGroupMinimized, !selecting, panel?.inlineEditor == nil, let store, let selected = group.selected,
              store.canActivateFromFrame, NSApp.modalWindow == nil else { return }
        // Options such as the native color picker must keep their own focus.
        if NSApp.isActive, let key = NSApp.keyWindow, key !== window, key is NSPanel { return }
        if store.accessibility.isFocused(selected), let panel {
            let members = Set(group.windows.map(\.id))
            let order = store.accessibility.frontToBackWindowIDs().filter { $0 != CGWindowID(panel.windowNumber) }
            if order.first == selected.id, Set(order.prefix { members.contains($0) }) == members {
                // Already at the front: repair only the header if necessary.
                // Raising every inactive tab again can flash its contents.
                reorderHeaderBehindFrontGroup(selected)
                store.windowActivated(selected, in: group, explicit: true)
                return
            }
        }
        select(selected.id, bringingGroupForward: true)
    }

    func refreshTitle() {
        guard let selected = group.selected else { return }
        window?.title = "\(group.name) — \(selected.tabName)"
    }

    private func refreshWindowTitle(_ id: CGWindowID) {
        guard !closing, let store, store.hasAccess,
              let index = group.windows.firstIndex(where: { $0.id == id }),
              let title = store.accessibility.windowTitle(group.windows[index]),
              title != group.windows[index].title else { return }
        // Keep the real title fresh even under a custom name, so clearing that
        // name restores the current window title rather than the initial one.
        var member = group.windows[index]
        member.title = title
        member.automaticRule = TabRenameRule.match(title, rules: store.renameRules)
        group.windows[index] = member
        if id == group.selectedID { refreshTitle() }
    }

    func reconcileMembership() {
        observation.setWindows(group.windows)
        let remaining = Set(group.windows.map(\.id))
        if group.selected == nil,
           let fallback = stack.backToFront.reversed().first(where: { remaining.contains($0) }) ?? group.windows.first?.id {
            group.selectedID = fallback
        }
        stack.select(group.selectedID, among: group.windows.map(\.id), previous: nil)
        observeSelectedWindow()
        refreshTitle()
        panel?.showHeader(behind: group.selectedID)
    }

    @discardableResult
    func select(_ id: CGWindowID, bringingGroupForward: Bool = false,
                activating: Bool = true, forceRaise: Bool = false) -> Bool {
        guard !selecting, !closing, let store, let window,
              let next = group.windows.first(where: { $0.id == id }) else { return false }
        guard !isGroupMinimized else { return false }
        if activating { workspaceFocus.release() }
        // Touching an already active tab must not raise every other app first.
        // That sequence itself can show intermediate windows for a frame.
        if !forceRaise, !bringingGroupForward, !synchronizationPaused, id == group.selectedID, window.isVisible, !window.isMiniaturized,
           store.accessibility.isFocused(next) {
            panel?.showHeader(behind: id)
            if activating { store.windowActivated(next, in: group, explicit: true) }
            return true
        }
        selecting = true
        pauseSynchronization()
        defer { selecting = false; resumeSynchronization() }
        let targetFrame = contentFrame
        let alreadyPositioned = store.accessibility.frame(next.element).map {
            abs($0.minX - targetFrame.minX) < 1 && abs($0.minY - targetFrame.minY) < 1
                && abs($0.width - targetFrame.width) < 1 && abs($0.height - targetFrame.height) < 1
        } ?? false
        guard store.accessibility.ensureVisible(next),
              alreadyPositioned || store.accessibility.setFrame(targetFrame, next) else {
            store.report("No se ha podido mostrar la ventana de \(next.appName). Comprueba que sigue abierta y que Accesibilidad está activada.")
            return false
        }
        stack.select(id, among: group.windows.map(\.id), previous: group.selectedID)
        group.selectedID = id
        refreshTitle()
        if let actual = store.accessibility.frame(next.element) { fitFrame(to: actual) }
        if bringingGroupForward {
            for memberID in stack.backToFront where memberID != id {
                if let member = group.windows.first(where: { $0.id == memberID }) {
                    store.accessibility.raise(member, activating: false)
                }
            }
        }
        pendingActivation = activating && NSWorkspace.shared.frontmostApplication?.processIdentifier != next.pid ? id : nil
        store.accessibility.raise(next, activating: activating, focusing: activating)
        panel?.showHeader(behind: id)
        if activating { store.windowActivated(next, in: group, explicit: true) }
        return true
    }

    func pauseSynchronization() {
        layoutRevision += 1
        serverObservation?.setWindow(nil)
        lastDirectGeometryUpdate = .distantPast
        followingNativeWindow = false
        lastObservedNativeFrame = nil
        unfittableNativeFrame = nil
        nativeGeometryPending = false
        synchronizationPaused = true
        displayLoop.stop()
        synchronizer.pause()
        lastSubmittedFrame = nil
        needsSettlement = false
    }

    func resumeSynchronization() {
        guard !isGroupMinimized, !closing else { return }
        observation.setWindows(group.windows)
        synchronizationPaused = false
        observeSelectedWindow()
        synchronizer.resume()
        submitLayout()
        startDisplayLoop()
    }

    private func submitLayout(settling: Bool = false) {
        guard !closing, !changingFrame, !synchronizationPaused, let window,
              !window.isMiniaturized, let store, store.hasAccess, let selected = group.selected else { return }
        let frame = contentFrame
        guard settling || frame != lastSubmittedFrame else { return }
        if frame != lastSubmittedFrame {
            layoutRevision += 1
            lastSubmittedFrame = frame
            lastFrameChange = Date()
            needsSettlement = true
            startDisplayLoop()
        }
        // While the user manipulates a real app window, it owns the geometry.
        // Only its siblings receive AX writes; never write back into that drag.
        let others = group.windows.filter { $0.id != selected.id }
        let members = followingNativeWindow ? others : [selected] + others
        var completion: (@Sendable (CGRect?) -> Void)?
        if settling {
            let selectedID = selected.id
            let revision = layoutRevision
            completion = { [weak self] actual in
                _ = Task<Void, Never> { @MainActor [weak self] in
                    guard let self, !self.closing, !self.synchronizationPaused,
                          self.layoutRevision == revision, !self.followingNativeWindow,
                          self.contentFrame == frame, self.group.selectedID == selectedID,
                          NSEvent.pressedMouseButtons == 0, let actual else { return }
                    self.fitFrame(to: actual)
                }
            }
        }
        synchronizer.submit(.init(frame: frame,
                                  mainScreenHeight: store.accessibility.mainScreenHeight,
                                  targets: members.map { .init(id: $0.id, element: $0.element, pid: $0.pid) },
                                  completion: completion))
    }

    private func startDisplayLoop() {
        guard !closing, !synchronizationPaused, store?.hasAccess == true, let window else { return }
        displayLoop.start(for: window)
    }

    private func observeSelectedWindow() {
        let selected = synchronizationPaused ? nil : group.selected.map { WindowServerMonitor.Window(id: $0.id, pid: $0.pid) }
        if let serverObservation {
            serverObservation.setWindow(selected)
        } else {
            serverObservation = WindowServerMonitor.shared.observe(selected) { [weak self] id in
                self?.nativeGeometryChanged(id, direct: true)
            }
        }
    }

    func nativeInteractionBegan() {
        guard !headerInteraction, let selected = group.selected,
              selected.pid == NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        // Wake from the input event, before a possibly delayed AX move notice.
        startDisplayLoop()
    }

    private func displayTick() -> Bool {
        guard !closing else { return false }
        guard !synchronizationPaused, let window, !window.isMiniaturized,
              store?.hasAccess == true else { return false }
        if headerInteraction, NSEvent.pressedMouseButtons == 0, !window.inLiveResize {
            headerInteraction = false
            positionHeader(above: contentFrame)
            scheduleFocusReconciliation()
        }
        // AX move notifications can arrive late (or only at the end of a drag).
        // Probe the selected frontmost app while the mouse is down, without
        // paying for AX focus IPC on each display frame or polling idle apps.
        let mayBeNativeDrag = !headerInteraction && !selecting && NSEvent.pressedMouseButtons & 1 != 0
            && group.selected?.pid == NSWorkspace.shared.frontmostApplication?.processIdentifier
        if followingNativeWindow {
            // Direct events already applied the latest geometry. Resume public
            // display-rate probing after one actual display interval. A fixed
            // 33 ms grace could undersample a 60/120 Hz drag between notices.
            if Date().timeIntervalSince(lastDirectGeometryUpdate) >= displayLoop.frameInterval {
                followNativeGeometry()
            }
            if NSEvent.pressedMouseButtons == 0, Date().timeIntervalSince(lastNativeChange) > 0.15 {
                followingNativeWindow = false
                lastObservedNativeFrame = nil
                lastSubmittedFrame = nil
            }
        } else if nativeGeometryPending || mayBeNativeDrag {
            beginFollowingNativeWindowIfNeeded()
        }
        submitLayout()
        let now = Date()
        let interacting = NSEvent.pressedMouseButtons != 0 || window.inLiveResize
        if needsSettlement, !followingNativeWindow, !interacting, now.timeIntervalSince(lastFrameChange) >= 0.12 {
            needsSettlement = false
            submitLayout(settling: true)
        }
        // No display callbacks at idle. Mouse/AX events and local window
        // delegates wake us again, retaining full display cadence for gestures.
        return headerInteraction || followingNativeWindow || nativeGeometryPending
            || needsSettlement || mayBeNativeDrag || window.inLiveResize
    }

    private func beginHeaderInteraction() {
        store?.beginFrameInteraction()
        unfittableNativeFrame = nil
        headerInteraction = true
        nativeGeometryPending = false
        if followingNativeWindow {
            followingNativeWindow = false
            lastObservedNativeFrame = nil
            layoutRevision += 1
            lastSubmittedFrame = nil
        }
        startDisplayLoop()
    }

    private func nativeGeometryChanged(_ id: CGWindowID, direct: Bool = false) {
        guard id == group.selectedID, !closing, !synchronizationPaused, !selecting,
              !changingFrame, !headerInteraction, let window, !window.isMiniaturized,
              !window.inLiveResize, store?.hasAccess == true else { return }
        if followingNativeWindow {
            if direct {
                if followNativeGeometry() { lastDirectGeometryUpdate = Date() }
                submitLayout()
            } else { lastNativeChange = Date() }
        } else {
            nativeGeometryPending = true
            if direct {
                beginFollowingNativeWindowIfNeeded()
                if followingNativeWindow { lastDirectGeometryUpdate = Date() }
            }
        }
        startDisplayLoop()
    }

    private func beginFollowingNativeWindowIfNeeded() {
        // Own AX writes also produce notifications. Never turn a pending header
        // layout or its minimum-size settlement into an external move.
        guard !headerInteraction, !changingFrame,
              let selected = group.selected, let store,
              !synchronizer.isBusy(for: selected.id) else { return }
        guard let actual = store.accessibility.windowServerFrame(selected),
              differsFromContent(actual) else {
            nativeGeometryPending = false
            return
        }
        if needsSettlement {
            // A new native drag may start before the previous header layout has
            // settled. The focused app can take ownership once its writes drain.
            guard NSEvent.pressedMouseButtons != 0,
                  store.accessibility.focusedWindow(in: group.windows)?.id == selected.id else { return }
        }
        nativeGeometryPending = false
        if actual == unfittableNativeFrame, !differsFromContent(Self.fittedContentFrame(actual)) { return }
        unfittableNativeFrame = nil
        layoutRevision += 1
        followingNativeWindow = true
        lastObservedNativeFrame = actual
        synchronizer.invalidate(selected.id)
        lastNativeChange = Date()
        positionHeader(above: actual)
        lastSubmittedFrame = nil
        submitLayout()
    }

    @discardableResult private func followNativeGeometry() -> Bool {
        guard let selected = group.selected,
              let actual = store?.accessibility.windowServerFrame(selected) else { return false }
        guard lastObservedNativeFrame != actual else { return true }
        // Compare successive native frames, not the constrained group frame:
        // a maximized window stays different until we correct it after release.
        // That difference must not keep postponing the correction forever.
        lastObservedNativeFrame = actual
        lastNativeChange = Date()
        positionHeader(above: actual)
        lastSubmittedFrame = nil
        return true
    }

    private func differsFromContent(_ actual: CGRect) -> Bool {
        let expected = contentFrame
        return abs(actual.minX - expected.minX) > 0.5 || abs(actual.minY - expected.minY) > 0.5
            || abs(actual.width - expected.width) > 0.5 || abs(actual.height - expected.height) > 0.5
    }

    func setStripWidth(_ width: CGFloat) {
        guard !closing, let window, width != stripWidth else { return }
        stripWidth = width
        let frame = WindowGeometry.tabPanel(above: contentFrame, stripWidth: width)
        guard frame != window.frame else { return }
        changingFrame = true
        window.setFrame(frame, display: true)
        changingFrame = false
    }

    private func positionHeader(above actual: CGRect) {
        guard let window else { return }
        let fitted = Self.fittedContentFrame(actual)
        let headerFrame = WindowGeometry.tabPanel(above: fitted, stripWidth: stripWidth)
        changingFrame = true
        contentSize = fitted.size
        // A move needs neither a resize nor a synchronous redraw of the tabs.
        if window.frame.size == headerFrame.size {
            if window.frame.origin != headerFrame.origin { window.setFrameOrigin(headerFrame.origin) }
        } else {
            window.setFrame(headerFrame, display: false)
        }
        changingFrame = false
    }

    private static func fittedContentFrame(_ actual: CGRect) -> CGRect {
        let screens = NSScreen.screens
        guard let index = WindowGeometry.screenIndex(for: actual, in: screens.map(\.frame)) else { return actual }
        return WindowGeometry.fittingContent(actual, to: screens[index].visibleFrame)
    }

    // Only reconcile app-enforced minimum sizes after interaction has settled.
    // Doing this after every AX write used stale bounds and undid live resizing.
    private func fitFrame(to actual: CGRect) {
        guard let window, !window.inLiveResize else { return }
        let fitted = Self.fittedContentFrame(actual)
        // If an app refuses a smaller size, keep the fitted header in view
        // without repeatedly resubmitting the same impossible size request.
        guard differsFromContent(fitted) else {
            unfittableNativeFrame = differsFromContent(actual) ? actual : nil
            return
        }
        unfittableNativeFrame = nil
        positionHeader(above: fitted)
        lastSubmittedFrame = nil
        submitLayout()
    }

    func followSelectedWindow() {
        // Fallback for apps that don't publish title-change notifications. This
        // runs in the existing health poll, never in the display-link loop.
        for id in group.windows.map(\.id) { refreshWindowTitle(id) }
        // Retry focus reconciliation for apps that don't publish AX focus events,
        // and release observers when the health poll removes a closed window.
        observation.setWindows(group.windows)
        if isGroupMinimized {
            // Dock restoration can precede focus, or arrive without an AX event.
            guard !minimizationPending, let store else { return }
            let visible = Set(store.accessibility.frontToBackWindowIDs())
            for member in group.windows where !visible.contains(member.id) && !minimizedMembers.contains(member.id) {
                if store.accessibility.isMinimized(member) { minimizedMembers.insert(member.id) }
            }
            if let restored = group.windows.first(where: {
                minimizedMembers.contains($0.id) && visible.contains($0.id) && !store.accessibility.isMinimized($0)
            }) {
                restoreGroup(selecting: restored.id)
            }
            return
        }
        scheduleFocusReconciliation()
        // The slow health poll must not fight pending layouts or live gestures.
        guard !changingFrame, !closing, !synchronizationPaused, !followingNativeWindow, !headerInteraction, !needsSettlement,
              !synchronizer.isBusy, NSEvent.pressedMouseButtons == 0,
              Date().timeIntervalSince(lastFrameChange) > 0.2,
              let window, !window.inLiveResize, !window.isMiniaturized,
              let store, let member = group.selected else { return }
        if store.accessibility.isMinimized(member) { minimizeGroup(from: member.id); return }
        guard let actual = store.accessibility.frame(member.element) else { return }
        let target = contentFrame
        let fitted = Self.fittedContentFrame(actual)
        if actual == unfittableNativeFrame, !differsFromContent(fitted) { return }
        if abs(target.minX - actual.minX) > 2 || abs(target.minY - actual.minY) > 2
            || abs(target.width - actual.width) > 2 || abs(target.height - actual.height) > 2
            || differsFromContent(fitted) {
            synchronizer.invalidate(member.id)
            positionHeader(above: actual)
            lastSubmittedFrame = nil
            submitLayout()
        }
    }

    func closeFrame() {
        closing = true
        let restorationCompletion = requestedRestore?.completion
        requestedRestore = nil
        restorationCompletion?()
        pendingSelection = nil
        pendingActivation = nil
        observation.stop()
        serverObservation?.stop()
        serverObservation = nil
        observation.minimizationChanged = nil
        observation.geometryChanged = nil
        observation.focusChanged = nil
        observation.titleChanged = nil
        observation.windowsMayHaveClosed = nil
        observation.windowDestroyed = nil
        synchronizer.pause()
        displayLoop.stop()
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        window?.delegate = nil
        panel?.dismissHeader()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { store?.dissolve(group); return false }
    func windowWillMove(_ notification: Notification) { startDisplayLoop() }
    func windowWillStartLiveResize(_ notification: Notification) { startDisplayLoop() }
    func windowDidMove(_ notification: Notification) { submitLayout() }
    func windowDidResize(_ notification: Notification) { submitLayout() }
    func windowDidEndLiveResize(_ notification: Notification) {
        finishResize()
    }
    private func finishResize() {
        submitLayout(settling: true)
        needsSettlement = false
    }

    private func minimizationChanged(_ id: CGWindowID, minimized: Bool) {
        guard !closing, let store, store.hasAccess,
              let member = group.windows.first(where: { $0.id == id }) else { return }
        if minimized {
            if isGroupMinimized {
                minimizedMembers.insert(id)
            } else if store.accessibility.isMinimized(member) {
                minimizeGroup(from: id)
            }
        } else if isGroupMinimized, !store.accessibility.isMinimized(member) {
            restoreGroup(selecting: id)
        }
    }

    private func minimizeGroup(from id: CGWindowID) {
        guard !closing, let panel, !panel.groupMinimized else { return }
        pendingSelection = nil
        pendingActivation = nil
        minimizedMembers = [id]
        panel.groupMinimized = true
        pauseSynchronization()
        minimizationPending = true
        setPeersMinimized(true, excluding: id) { [weak self] in
            guard let self, !self.closing else { return }
            self.minimizationPending = false
            if let requested = self.requestedRestore {
                self.requestedRestore = nil
                self.restoreGroup(selecting: requested.id, activating: requested.activating, completion: requested.completion)
            }
        }
    }

    private func restoreGroup(selecting id: CGWindowID, activating: Bool = true, completion: (() -> Void)? = nil) {
        guard !closing, isGroupMinimized else { completion?(); return }
        guard !minimizationPending else {
            let previousCompletion = requestedRestore?.completion
            requestedRestore = (id, activating, completion)
            previousCompletion?()
            return
        }
        defer { completion?() }
        guard let target = group.windows.first(where: { $0.id == id }) ?? group.windows.first else { return }
        minimizedMembers.removeAll()
        panel?.groupMinimized = false
        setPeersMinimized(false, excluding: target.id)
        if !select(target.id, activating: activating) { resumeSynchronization() }
    }

    // AX writes can block until the receiving app finishes its animation.
    // Send each request independently, without blocking AppKit or the next app.
    private func setPeersMinimized(_ minimized: Bool, excluding id: CGWindowID,
                                   completion: (@MainActor @Sendable () -> Void)? = nil) {
        let batch = DispatchGroup()
        for member in group.windows where member.id != id {
            let target = LiveWindowSynchronizer.Target(id: member.id, element: member.element, pid: member.pid)
            DispatchQueue.global(qos: .userInitiated).async(group: batch) {
                _ = AXUIElementSetAttributeValue(target.element, kAXMinimizedAttribute as CFString,
                                                 minimized ? kCFBooleanTrue : kCFBooleanFalse)
            }
        }
        if let completion { batch.notify(queue: .main, execute: completion) }
    }
}
