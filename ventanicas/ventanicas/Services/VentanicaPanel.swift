import AppKit
import SwiftUI

/// This native window occupies only the tab header. There is no window, material
/// or mouse-catching surface behind or around the grouped apps.
@MainActor
class VentanicaPanel: NSPanel {
    static let frameStyle: NSWindow.StyleMask = [.borderless, .miniaturizable, .resizable, .nonactivatingPanel]
    var interactionBegan: (() -> Void)?
    var activationRequested: (() -> Void)?
    private var isClosing = false
    private weak var headerDragView: HeaderDragView?
    private weak var glassSurface: NSView?
    private var suppressMouseActivation = false

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func installContent<Content: View>(_ content: Content) {
        let hosting = FrameHostingView(rootView: content)
        hosting.wantsLayer = true
        hosting.sizingOptions = []
        // Position the visible pill using the window frame itself: no native
        // titlebar or hosting safe-area inset may add to the 10-point app gap.
        hosting.safeAreaRegions = []
        hosting.frame = NSRect(origin: .zero, size: frame.size)
        hosting.autoresizingMask = [.width, .height]
        let container = HeaderContentView(frame: hosting.frame)
        container.wantsLayer = true
        container.layer?.cornerRadius = WindowGeometry.header / 2
        container.layer?.cornerCurve = .circular
        container.layer?.masksToBounds = true
        container.layer?.needsDisplayOnBoundsChange = true
        let foreground = HeaderForegroundView(frame: container.bounds)
        foreground.autoresizingMask = [.width, .height]
        foreground.addSubview(hosting)
        let dragView = HeaderDragView(frame: container.bounds)
        dragView.autoresizingMask = [.width, .height]
        dragView.isEnabled = false // wait until SwiftUI has supplied control bounds
        foreground.addSubview(dragView, positioned: .above, relativeTo: hosting)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: container.bounds)
            glass.cornerRadius = WindowGeometry.header / 2
            glass.style = .regular
            glass.autoresizingMask = [.width, .height]
            // Only contentView is guaranteed to render above the glass. A
            // SwiftUI glass background can otherwise refract the tabs themselves.
            glass.contentView = foreground
            container.addSubview(glass)
            glassSurface = glass
        } else {
            container.addSubview(foreground)
        }
        headerDragView = dragView
        contentView = container
        ignoresMouseEvents = false
        invalidateShadow()
        minSize = NSSize(width: 460, height: WindowGeometry.header)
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

    func setHeaderTint(_ color: NSColor?) {
        if #available(macOS 26.0, *), let glass = glassSurface as? NSGlassEffectView {
            glass.tintColor = color?.withAlphaComponent(0.25)
        }
    }

    func suppressActivationForMouseSequence() { suppressMouseActivation = true }

    // Native controls publish their identity, rather than an asynchronously
    // measured SwiftUI rect. Hit testing converts their current bounds live.
    func registerHeaderControl(_ control: NSView) { headerDragView?.interactiveControls.add(control) }
    func unregisterHeaderControl(_ control: NSView) { headerDragView?.interactiveControls.remove(control) }

    func showHeader(behind memberID: CGWindowID) {
        guard !isClosing, !isMiniaturized else { return }
        order(.below, relativeTo: Int(memberID))
    }

    override func close() {
        isClosing = true
        activationRequested = nil
        interactionBegan = nil
        super.close()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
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
        // A behind-window material alone can leave fully transparent pixels in
        // the window's own surface. WindowServer can pass clicks through those
        // pixels before AppKit ever gets to hitTest. Paint the entire visible
        // pill into that surface, keeping it translucent and its corners clear.
        NSColor.windowBackgroundColor.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2,
                     yRadius: bounds.height / 2).fill()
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
