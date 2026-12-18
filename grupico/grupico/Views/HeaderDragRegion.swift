import AppKit

@MainActor
final class HeaderDragView: NSView {
    // Resolve each event in the current view hierarchy, even mid-animation.
    // Without a mounted tab strip, never intercept a potential tab click.
    var canDragAtWindowPoint: ((CGPoint) -> Bool)?
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local),
              canDragAtWindowPoint?(convert(local, to: nil)) == true else { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        NSApp.preventWindowOrdering()
        window?.performDrag(with: event)
    }
}
