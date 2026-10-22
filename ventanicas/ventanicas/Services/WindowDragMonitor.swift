import AppKit

@MainActor
final class WindowDragMonitor {
    private let accessibility: AccessibilityService
    private var monitor: Any?
    private var dragged: ManagedWindow?
    private var lastUpdate = Date.distantPast
    var isEnabled: () -> Bool = { true }
    var mayDrag: (ManagedWindow) -> Bool = { _ in true }
    var onHover: (ManagedWindow?, CGPoint) -> Void = { _, _ in }
    var onDrop: (ManagedWindow, CGPoint) -> Void = { _, _ in }

    init(accessibility: AccessibilityService) { self.accessibility = accessibility }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        dragged = nil
        onHover(nil, NSEvent.mouseLocation)
    }

    private func handle(_ event: NSEvent) {
        guard isEnabled(), accessibility.isTrusted else {
            dragged = nil
            onHover(nil, NSEvent.mouseLocation)
            return
        }
        let point = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown:
            dragged = accessibility.visibleWindows(at: point, firstOnly: true).first
            if let dragged, !mayDrag(dragged) { self.dragged = nil }
        case .leftMouseDragged, .flagsChanged:
            guard let dragged else { return }
            guard event.modifierFlags.contains(.control),
                  let frame = accessibility.frame(dragged.element),
                  WindowGeometry.moved(dragged.originalFrame, to: frame) else {
                onHover(nil, point)
                return
            }
            guard Date().timeIntervalSince(lastUpdate) > 0.12 else { return }
            lastUpdate = Date()
            onHover(dragged, point)
        case .leftMouseUp:
            defer { dragged = nil; onHover(nil, point) }
            guard let dragged, event.modifierFlags.contains(.control),
                  let frame = accessibility.frame(dragged.element),
                  WindowGeometry.moved(dragged.originalFrame, to: frame) else { return }
            onDrop(dragged, point)
        default: break
        }
    }
}
