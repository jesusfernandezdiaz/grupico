import AppKit
import SwiftUI

/// Publishes SwiftUI control bounds to the native input layer installed above
/// the hosting view. A representable overlay alone can sit below native scroll views.
struct HeaderDragRegion: NSViewRepresentable {
    let excludedFrames: [CGRect]
    var isTabDragActive = false
    var tintColor: NSColor?

    func makeNSView(context: Context) -> HeaderDragConfigurationView { HeaderDragConfigurationView() }

    func updateNSView(_ view: HeaderDragConfigurationView, context: Context) {
        view.excludedFrames = excludedFrames
        view.isTabDragActive = isTabDragActive
        view.tintColor = tintColor
        view.publish()
    }
}

@MainActor
final class HeaderDragConfigurationView: NSView {
    var excludedFrames: [CGRect] = []
    var isTabDragActive = false
    var tintColor: NSColor?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        publish()
    }

    func publish() {
        (window as? VentanicaPanel)?.setHeaderTint(tintColor)
        (window as? VentanicaPanel)?.configureHeaderDragging(excluding: excludedFrames, isTabDragActive: isTabDragActive)
    }
}

@MainActor
final class HeaderDragView: NSView {
    var excludedFrames: [CGRect] = []
    let interactiveControls = NSHashTable<NSView>.weakObjects()
    var isEnabled = true
    var rounded = false
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard isEnabled,
              bounds.contains(local),
              !rounded || NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).contains(local),
              !excludedFrames.contains(where: { $0.contains(local) }),
              !interactiveControls.allObjects.contains(where: { control in
                  control.window === window && !control.isHiddenOrHasHiddenAncestor &&
                      control.bounds.contains(convert(local, to: control))
              }) else { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        NSApp.preventWindowOrdering()
        window?.performDrag(with: event)
    }
}
