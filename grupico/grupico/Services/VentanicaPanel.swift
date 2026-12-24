import AppKit
import SwiftUI

// Both the header and individual tabs live in flipped views. Move their
// contents down by one height, keeping the window and hit regions stationary.
@MainActor
enum TabSlide {
    static func run(_ view: NSView, entering: Bool, completion: @escaping @MainActor () -> Void = {}) {
        let hidden = CGPoint(x: 0, y: view.bounds.height)
        let end: CGPoint = entering ? .zero : hidden
        guard view.bounds.height > 0, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            view.setFrameOrigin(end)
            completion()
            return
        }
        if entering && view.frame.origin == .zero { view.setFrameOrigin(hidden) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = entering ? 0.18 : 0.14
            context.timingFunction = CAMediaTimingFunction(name: entering ? .easeOut : .easeIn)
            context.allowsImplicitAnimation = true
            view.animator().setFrameOrigin(end)
        } completionHandler: {
            MainActor.assumeIsolated { completion() }
        }
    }
}

/// This native window occupies only the tab header. There is no window, material
/// or mouse-catching surface behind or around the grouped apps.
@MainActor
class VentanicaPanel: NSPanel {
    static let frameStyle: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
    var interactionBegan: (() -> Void)?
    var activationRequested: (() -> Void)?
    private var isClosing = false
    private weak var foreground: HeaderForegroundView?
    private var needsEntrance = true
    private weak var headerDragView: HeaderDragView?
    private var suppressMouseActivation = false
    private var referenceWindowID: CGWindowID?
    private var spaceObserver: NSObjectProtocol?
    private var spaceReconciliationTimer: Timer?
    private var activationObservers: [NSObjectProtocol] = []
    private(set) weak var inlineEditor: TabNameEditor?

    override var canBecomeKey: Bool { inlineEditor != nil }
    override var canBecomeMain: Bool { false }

    func beginInlineEditing(_ editor: TabNameEditor) {
        inlineEditor?.finish(commit: true)
        inlineEditor = editor
        suppressActivationForMouseSequence()
        makeKey()
        guard makeFirstResponder(editor) else { editor.finish(commit: false); return }
        // selectText(_:) ends and recreates an existing field editor, which
        // would look like a completed rename to its delegate.
        editor.currentEditor()?.selectAll(nil)
    }

    func endInlineEditing(_ editor: TabNameEditor) {
        guard inlineEditor === editor else { return }
        inlineEditor = nil
        makeFirstResponder(nil)
        if isKeyWindow { resignKey() }
    }

    override func resignKey() {
        super.resignKey()
        inlineEditor?.finish(commit: true)
    }

    func installContent<Content: View>(_ content: Content) {
        let hosting = FrameHostingView(rootView: content)
        hosting.wantsLayer = true
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        hosting.frame = NSRect(origin: .zero, size: frame.size)
        hosting.autoresizingMask = [.width, .height]
        let container = HeaderContentView(frame: hosting.frame)
        container.wantsLayer = true
        let foreground = HeaderForegroundView(frame: container.bounds)
        self.foreground = foreground
        foreground.autoresizingMask = [.width, .height]
        foreground.addSubview(hosting)
        let dragView = HeaderDragView(frame: container.bounds)
        dragView.autoresizingMask = [.width, .height]
        foreground.addSubview(dragView, positioned: .above, relativeTo: hosting)
        container.addSubview(foreground)
        headerDragView = dragView
        contentView = container
        ignoresMouseEvents = false
        invalidateShadow()
        minSize = NSSize(width: 1, height: WindowGeometry.header)
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: WindowGeometry.header)
        isMovable = true
        // HeaderDragView starts native dragging only outside tabs and menus.
        isMovableByWindowBackground = false
        for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }
        collectionBehavior = WindowSpaces.shared?.canAssignHeaders == true
            ? [.managed, .ignoresCycle, .fullScreenNone]
            : [.transient, .ignoresCycle, .fullScreenNone]
        // A managed header belongs to the reference window's desktop, allowing
        // WindowServer to carry both through the native Space animation.
        if spaceObserver == nil {
            spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.reconcileSpaceTransition() } }
            for name in [NSApplication.willBecomeActiveNotification, NSApplication.didBecomeActiveNotification] {
                activationObservers.append(NotificationCenter.default.addObserver(
                    forName: name, object: nil, queue: .main
                ) { [weak self] _ in MainActor.assumeIsolated { self?.reconcileSpaceVisibility() } })
            }
        }
    }

    func configureHeaderDragging(_ canDrag: @escaping (CGPoint) -> Bool) {
        headerDragView?.canDragAtWindowPoint = canDrag
    }

    func suppressActivationForMouseSequence() { suppressMouseActivation = true }

    var groupMinimized = false {
        didSet {
            guard groupMinimized, !oldValue else { return }
            spaceReconciliationTimer?.invalidate()
            spaceReconciliationTimer = nil
            inlineEditor?.finish(commit: false)
            needsEntrance = true
            ignoresMouseEvents = true
            guard let foreground, isVisible else { orderOut(nil); return }
            TabSlide.run(foreground, entering: false) { [weak self] in
                guard let self, self.groupMinimized else { return }
                self.orderOut(nil)
            }
        }
    }

    func showHeader(behind memberID: CGWindowID) {
        referenceWindowID = memberID
        reconcileSpaceVisibility()
    }

    private func reconcileSpaceTransition() {
        spaceReconciliationTimer?.invalidate()
        spaceReconciliationTimer = nil
        reconcileSpaceVisibility()
        guard !isClosing, !groupMinimized else { return }
        // The Space notification can precede WindowServer's onscreen metadata.
        // Retry at frame cadence during the transition, rather than waiting for
        // the 750 ms health poll (which only repairs the focused group's order).
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(1))
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.spaceReconciliationTimer === timer,
                      !self.isClosing, !self.groupMinimized else { timer.invalidate(); return }
                self.reconcileSpaceVisibility(reordering: false)
                if clock.now >= deadline {
                    timer.invalidate()
                    self.spaceReconciliationTimer = nil
                }
            }
        }
        spaceReconciliationTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func reconcileSpaceVisibility(reordering: Bool = true) {
        guard !isClosing, !groupMinimized else { return }
        guard let memberID = referenceWindowID,
              let entries = CGWindowListCopyWindowInfo(.optionIncludingWindow, memberID) as? [[String: Any]],
              let reference = entries.first(where: { $0[kCGWindowNumber as String] as? CGWindowID == memberID }) else {
            hideUnattachedHeader()
            return
        }
        let spaces = WindowSpaces.shared
        var attached = false
        if let spaces, spaces.canAssignHeaders, let desktop = spaces.desktop(memberID) {
            let behavior: NSWindow.CollectionBehavior = [.managed, .ignoresCycle, .fullScreenNone]
            if collectionBehavior != behavior { collectionBehavior = behavior }
            attached = spaces.assignHeader(self, to: desktop)
        }
        if !attached {
            let fallback: NSWindow.CollectionBehavior = [.transient, .ignoresCycle, .fullScreenNone]
            if collectionBehavior != fallback { collectionBehavior = fallback }
        }
        let onscreen = reference[kCGWindowIsOnscreen as String] as? Bool == true
        if !onscreen {
            guard attached, spaces?.isOrderedIn(memberID) == true else {
                hideUnattachedHeader()
                return
            }
            // Another desktop (or a Space mid-gesture) is not an ordered-out
            // window. Keep the header in the compositor so it slides with it.
            inlineEditor?.finish(commit: true)
            ignoresMouseEvents = true
            if !isVisible { order(.below, relativeTo: Int(memberID)) }
            needsEntrance = false
            foreground?.setFrameOrigin(.zero)
            return
        }
        ignoresMouseEvents = false
        if reordering || !isVisible || (!attached && !isOnActiveSpace) {
            order(.below, relativeTo: Int(memberID))
        }
        if needsEntrance, let foreground {
            needsEntrance = false
            TabSlide.run(foreground, entering: true)
        }
    }

    private func hideUnattachedHeader() {
        inlineEditor?.finish(commit: true)
        ignoresMouseEvents = true
        if isVisible { orderOut(nil) }
    }

    func dismissHeader() {
        inlineEditor?.finish(commit: false)
        guard isVisible, !groupMinimized, let foreground else { close(); return }
        isClosing = true
        ignoresMouseEvents = true
        TabSlide.run(foreground, entering: false) { [self] in close() }
    }

    override func close() {
        inlineEditor?.finish(commit: false)
        isClosing = true
        activationRequested = nil
        interactionBegan = nil
        spaceReconciliationTimer?.invalidate()
        spaceReconciliationTimer = nil
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
        for observer in activationObservers { NotificationCenter.default.removeObserver(observer) }
        activationObservers.removeAll()
        super.close()
    }

    override func sendEvent(_ event: NSEvent) {
        if let editor = inlineEditor, event.type == .leftMouseDown || event.type == .rightMouseDown {
            if !editor.bounds.contains(editor.convert(event.locationInWindow, from: nil)) {
                editor.finish(commit: true)
            }
        }
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            NSApp.preventWindowOrdering()
            super.sendEvent(event)
            return
        }
        if event.type == .leftMouseDown {
            // Delaying ordering in the hit view only postpones the automatic
            // raise until mouse-up. Cancel it for the whole click sequence;
            // the controller explicitly orders this panel behind the apps.
            NSApp.preventWindowOrdering()
            suppressMouseActivation = false
            // A cancelled tab drag may leave its model payload around.
            // A fresh mouse-down ends that session before native hit testing;
            // don't wait for a later SwiftUI render to restore background input.
            interactionBegan?()
        }
        super.sendEvent(event)
        // Text selection and editing must not reactivate the grouped app.
        if inlineEditor != nil { return }
        if suppressMouseActivation {
            if event.type == .leftMouseUp || NSEvent.pressedMouseButtons == 0 { suppressMouseActivation = false }
            return
        }
        if (event.type == .leftMouseDown || event.type == .leftMouseUp), NSEvent.pressedMouseButtons == 0 {
            activationRequested?()
        }
    }
}

@MainActor
final class HeaderForegroundView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
final class HeaderContentView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        // WindowServer needs a nonzero alpha for input in the empty strip.
        NSColor.windowBackgroundColor.withAlphaComponent(0.001).setFill()
        bounds.fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

@MainActor
final class FrameHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { true }
}
