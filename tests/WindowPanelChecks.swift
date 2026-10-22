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
            panel.installContent(WindowFrameSurface(tint: nil))
            var failures: [String] = []
            if !(panel.contentView is HeaderContentView) || panel.ignoresMouseEvents {
                failures.append("header has no native painted mouse surface")
            }
            let dragRegion = HeaderDragView(frame: NSRect(x: 0, y: 0, width: 500, height: 40))
            let dragContainer = NSView(frame: dragRegion.frame)
            dragContainer.addSubview(dragRegion)
            dragRegion.excludedFrames = [CGRect(x: 8, y: 6, width: 140, height: 28),
                                         CGRect(x: 460, y: 6, width: 24, height: 28)]
            for point in [CGPoint(x: 60, y: 20), CGPoint(x: 470, y: 20)] {
                if dragRegion.hitTest(dragRegion.convert(point, to: dragContainer)) != nil {
                    failures.append("header dragging intercepts a tab or options menu")
                }
            }
            for point in [CGPoint(x: 300, y: 20), CGPoint(x: 300, y: 4),
                          CGPoint(x: 300, y: 36), CGPoint(x: 4, y: 20)] {
                if dragRegion.hitTest(dragRegion.convert(point, to: dragContainer)) !== dragRegion {
                    failures.append("free header space does not receive dragging at \(point)")
                }
            }
            // Control exclusions must follow native layout immediately, even
            // before SwiftUI has published another frame preference.
            let options = NSButton(frame: CGRect(x: 460, y: 6, width: 28, height: 28))
            dragContainer.addSubview(options, positioned: .below, relativeTo: dragRegion)
            dragRegion.interactiveControls.add(options)
            let savedExclusions = dragRegion.excludedFrames
            dragRegion.excludedFrames = [savedExclusions[0]]
            let originalOptionsPoint = options.convert(CGPoint(x: 14, y: 14), to: dragContainer)
            if dragRegion.hitTest(originalOptionsPoint) != nil {
                failures.append("native options button is intercepted by header dragging")
            }
            options.setFrameOrigin(CGPoint(x: 400, y: 6))
            let movedOptionsPoint = options.convert(CGPoint(x: 14, y: 14), to: dragContainer)
            if dragRegion.hitTest(movedOptionsPoint) != nil || dragRegion.hitTest(originalOptionsPoint) !== dragRegion {
                failures.append("options hit area did not follow native layout")
            }
            options.isHidden = true
            if dragRegion.hitTest(movedOptionsPoint) !== dragRegion {
                failures.append("hidden options control blocks header dragging")
            }
            dragRegion.excludedFrames = savedExclusions
            panel.configureHeaderDragging(excluding: dragRegion.excludedFrames, isTabDragActive: false)
            var foreground: NSView?
            if #available(macOS 26.0, *), let glass = panel.contentView?.subviews.first as? NSGlassEffectView {
                foreground = glass.contentView
                if !(foreground is HeaderForegroundView) || glass.cornerRadius != 20 {
                    failures.append("tabs are not in the glass foreground contentView")
                }
            } else {
                foreground = panel.contentView?.subviews.first
            }
            if let container = panel.contentView, let input = foreground?.subviews.last as? HeaderDragView {
                let backgroundPoint = input.convert(CGPoint(x: 300, y: 20), to: container)
                if container.hitTest(backgroundPoint) !== input {
                    failures.append("hosting content intercepts background dragging")
                }
                panel.configureHeaderDragging(excluding: dragRegion.excludedFrames, isTabDragActive: true)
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
                if abs(panel.frame.minY - member.frame.maxY - 10) > 0.5 {
                    failures.append("header gap is not 10 points")
                }
            }
            panel.showHeader(behind: CGWindowID(member.windowNumber))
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
