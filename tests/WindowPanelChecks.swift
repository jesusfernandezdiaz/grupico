import AppKit
import SwiftUI

@MainActor
private final class ClickProbeView: NSView {
    var receivedClicks = 0
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) { receivedClicks += 1 }
}

@main
enum WindowPanelChecks {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            let output = CommandLine.arguments[1]
            let area = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 900, height: 700)
            let rect = CGRect(x: area.minX + 80, y: area.minY + 80, width: 500, height: 350)
            let member = NSWindow(contentRect: rect, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            member.isReleasedWhenClosed = false
            member.orderFront(nil)
            let header = WindowGeometry.headerFrame(above: member.frame)
            let panel = VentanicaPanel(contentRect: header, styleMask: VentanicaPanel.frameStyle, backing: .buffered, defer: false)
            panel.setFrame(header, display: false)
            panel.isReleasedWhenClosed = false
            panel.isFloatingPanel = false
            panel.hidesOnDeactivate = false
            panel.installContent(Color.clear)
            var failures: [String] = []
            if !(panel.contentView is HeaderContentView) || panel.ignoresMouseEvents {
                failures.append("header has no native painted mouse surface")
            }
            let dragRegion = HeaderDragView(frame: NSRect(x: 0, y: 0, width: 500, height: 40))
            let dragContainer = NSView(frame: dragRegion.frame)
            dragContainer.addSubview(dragRegion)
            let tabFrames = [CGRect(x: 8, y: 6, width: 140, height: 28),
                                         CGRect(x: 460, y: 6, width: 24, height: 28)]
            dragRegion.canDragAtWindowPoint = { [weak dragRegion] point in
                guard let dragRegion else { return false }
                let local = dragRegion.convert(point, from: nil)
                return !tabFrames.contains { $0.contains(local) }
            }
            for point in [CGPoint(x: 60, y: 20), CGPoint(x: 470, y: 20)] {
                if dragRegion.hitTest(dragRegion.convert(point, to: dragContainer)) != nil {
                    failures.append("header dragging intercepts a tab")
                }
            }
            for point in [CGPoint(x: 300, y: 20), CGPoint(x: 300, y: 4),
                          CGPoint(x: 494, y: 20), CGPoint(x: 4, y: 20)] {
                if dragRegion.hitTest(dragRegion.convert(point, to: dragContainer)) !== dragRegion {
                    failures.append("free header space does not receive dragging at \(point)")
                }
            }
            panel.configureHeaderDragging { [weak panel] point in
                guard let foreground = panel?.contentView?.subviews.first else { return false }
                let local = foreground.convert(point, from: nil)
                return !tabFrames.contains { $0.contains(local) }
            }
            let foreground = panel.contentView?.subviews.first
            if !(foreground is HeaderForegroundView) {
                failures.append("tab panel still contains a full-width material")
            }
            if let container = panel.contentView, let input = foreground?.subviews.last as? HeaderDragView {
                let backgroundPoint = input.convert(CGPoint(x: 300, y: 20), to: container)
                if container.hitTest(backgroundPoint) !== input {
                    failures.append("hosting content intercepts background dragging")
                }
                foreground?.setFrameOrigin(CGPoint(x: 0, y: 8))
                let tabPoint = input.convert(CGPoint(x: 60, y: 12), to: container)
                if container.hitTest(tabPoint) === input {
                    failures.append("moving the foreground redirected a tab click to the group")
                }
                foreground?.setFrameOrigin(.zero)
                panel.configureHeaderDragging { _ in false }
                if container.hitTest(backgroundPoint) === input {
                    failures.append("drag region intercepts tab drops")
                }
            } else { failures.append("native header drag region is missing") }
            if !panel.isMovable || panel.isMovableByWindowBackground {
                failures.append("header does not use its explicit native drag region")
            }
            panel.contentView?.layoutSubtreeIfNeeded()
            if panel.styleMask.contains(.titled) { failures.append("header still has a native titlebar") }
            if let content = panel.contentView {
                let visibleBounds = panel.convertToScreen(content.convert(content.bounds, to: nil))
                if visibleBounds != panel.frame { failures.append("header content has an extra native inset") }
            }
            for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
                if panel.standardWindowButton(button)?.isHidden == false { failures.append("header still shows traffic lights") }
            }
            if !panel.collectionBehavior.contains(.transient) || panel.collectionBehavior.contains(.managed) {
                failures.append("header participates in Mission Control")
            }
            @MainActor func checkHeader(_ description: String) {
                let overlap = panel.frame.intersection(member.frame)
                if panel.frame.height != WindowGeometry.header || (!overlap.isNull && overlap.height > 0 && overlap.width > 0) {
                    failures.append(description)
                }
                if abs(panel.frame.minY - member.frame.maxY) > 0.5 {
                    failures.append("tabs are not flush with the app")
                }
            }
            panel.showHeader(behind: CGWindowID(member.windowNumber))
            panel.groupMinimized = true
            panel.showHeader(behind: CGWindowID(member.windowNumber))
            if !panel.ignoresMouseEvents || panel.isMiniaturized || panel.styleMask.contains(.miniaturizable) {
                failures.append("a minimized group must hide its header without a Dock window")
            }
            let deadline = Date().addingTimeInterval(0.6)
            while panel.isVisible && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            if panel.isVisible { failures.append("header still visible after the exit animation") }
            panel.groupMinimized = false
            panel.showHeader(behind: CGWindowID(member.windowNumber))
            if !panel.isVisible || panel.ignoresMouseEvents { failures.append("the restored group must show its header") }
            checkHeader("header overlaps the app or has expanded beyond its fixed height")
            panel.orderFrontRegardless()
            checkHeader("front ordering can cover app content")
            if panel.canBecomeKey || panel.canBecomeMain { failures.append("header can steal app focus") }
            if panel.minSize.height != WindowGeometry.header || panel.maxSize.height != WindowGeometry.header {
                failures.append("header height is not constrained")
            }
            let probe = ClickProbeView(frame: panel.contentView?.bounds ?? .zero)
            panel.contentView = probe
            if let down = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 100, y: 10), modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                             context: nil, eventNumber: 1, clickCount: 1, pressure: 1),
               let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: 100, y: 10), modifierFlags: [],
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                           context: nil, eventNumber: 2, clickCount: 1, pressure: 0) {
                app.sendEvent(down)
                app.sendEvent(up)
                if probe.receivedClicks != 1 { failures.append("header did not receive its click exactly once") }
                checkHeader("click expanded the header over the app")
            } else { failures.append("could not construct local click events") }
            var widened = header
            widened.size.width += 120
            panel.setFrame(widened, display: true)
            if panel.frame.width != widened.width { failures.append("header width cannot change") }
            checkHeader("width change expanded the header over the app")
            panel.close()
            member.close()
            let result = failures.isEmpty ? "PASS: header-only geometry, click delivery, focus and width resizing" : "FAIL: " + failures.joined(separator: "; ")
            try? result.write(toFile: output, atomically: true, encoding: .utf8)
            app.terminate(nil)
        }
        app.run()
    }
}
