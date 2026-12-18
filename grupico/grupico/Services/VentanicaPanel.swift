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

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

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
        dragView.isEnabled = false // wait until SwiftUI has supplied control bounds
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
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenNone]
    }

    func configureHeaderDragging(excluding frames: [CGRect], isTabDragActive: Bool) {
        headerDragView?.excludedFrames = frames
        // Don't start a competing group drag over the live tab's empty slot.
        headerDragView?.isEnabled = !isTabDragActive
    }

    func suppressActivationForMouseSequence() { suppressMouseActivation = true }

    var groupMinimized = false {
        didSet {
            guard groupMinimized, !oldValue else { return }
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
        guard !isClosing, !groupMinimized else { return }
        ignoresMouseEvents = false
        order(.below, relativeTo: Int(memberID))
        if needsEntrance, let foreground {
            needsEntrance = false
            TabSlide.run(foreground, entering: true)
        }
    }

    func dismissHeader() {
        guard isVisible, !groupMinimized, let foreground else { close(); return }
        isClosing = true
        ignoresMouseEvents = true
        TabSlide.run(foreground, entering: false) { [self] in close() }
    }

    override func close() {
        isClosing = true
        activationRequested = nil
        interactionBegan = nil
        super.close()
    }

    override func sendEvent(_ event: NSEvent) {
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
            headerDragView?.isEnabled = true
            interactionBegan?()
        }
        super.sendEvent(event)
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
