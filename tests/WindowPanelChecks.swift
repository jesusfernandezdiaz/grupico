import AppKit
import SwiftUI
import Darwin

@MainActor
private final class ClickProbeView: NSView {
    var receivedClicks = 0
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) { receivedClicks += 1 }
}

@main
enum WindowPanelChecks {
    @MainActor private static var desktopAssignmentCheck = "sibling desktop unavailable"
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
            if CommandLine.arguments.contains("--display-loop-only") {
                let failures = checkDisplayLoop(for: member)
                member.close()
                let result = failures.isEmpty ? "PASS: display-link frames, event tracking, idle stop, wake and teardown" : "FAIL: " + failures.joined(separator: "; ")
                try? result.write(toFile: output, atomically: true, encoding: .utf8)
                app.terminate(nil)
                return
            }
            let header = WindowGeometry.headerFrame(above: member.frame)
            let panel = VentanicaPanel(contentRect: header, styleMask: VentanicaPanel.frameStyle, backing: .buffered, defer: false)
            panel.setFrame(header, display: false)
            panel.isReleasedWhenClosed = false
            panel.isFloatingPanel = false
            panel.hidesOnDeactivate = false
            if CommandLine.arguments.contains("--inline-rename-only") {
                panel.contentView = ClickProbeView(frame: CGRect(origin: .zero, size: header.size))
                panel.orderFront(nil)
                let failures = checkInlineRename(in: panel)
                panel.close()
                member.close()
                let result = failures.isEmpty ? "PASS: inline rename keyboard focus, selection, Return, Escape, Tab, empty titles, outside click, blur and teardown" : "FAIL: " + failures.joined(separator: "; ")
                try? result.write(toFile: output, atomically: true, encoding: .utf8)
                app.terminate(nil)
                return
            }
            // The full panel checks also use a real compositor reference.
            // Let AppKit publish the fixture before testing header ordering.
            let fixtureDeadline = Date().addingTimeInterval(1)
            repeat {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(member.windowNumber)) as? [[String: Any]]
                if info?.first?[kCGWindowIsOnscreen as String] as? Bool == true { break }
            } while Date() < fixtureDeadline
            panel.installContent(Color.clear)
            if CommandLine.arguments.contains("--space-visibility-only") {
                let failures = checkSpaceVisibility(member: member, panel: panel)
                panel.close()
                member.close()
                let result = failures.isEmpty ? "PASS: native Mission Control exclusion (unmanaged and fading), header desktop membership, \(desktopAssignmentCheck), visibility across activation, Space changes, repeated ordering and missing windows" : "FAIL: " + failures.joined(separator: "; ")
                try? result.write(toFile: output, atomically: true, encoding: .utf8)
                app.terminate(nil)
                return
            }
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
            if panel.collectionBehavior.contains(.canJoinAllSpaces)
                || panel.collectionBehavior.contains(.moveToActiveSpace) {
                failures.append("header follows the active desktop instead of its group")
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
            failures.append(contentsOf: checkDisplayLoop(for: panel))
            if panel.canBecomeKey || panel.canBecomeMain { failures.append("header can steal app focus") }
            failures.append(contentsOf: checkInlineRename(in: panel))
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
            let result = failures.isEmpty ? "PASS: header-only geometry, click delivery, focus, width resizing and display-link event tracking" : "FAIL: " + failures.joined(separator: "; ")
            try? result.write(toFile: output, atomically: true, encoding: .utf8)
            app.terminate(nil)
        }
        app.run()
    }

    @MainActor private static func checkSpaceVisibility(member: NSWindow, panel: VentanicaPanel) -> [String] {
        var failures: [String] = []
        let memberID = CGWindowID(member.windowNumber)
        // AppKit batches ordering requests; wait for compositor metadata rather
        // than assuming orderFront/orderOut have reached WindowServer already.
        func waitForReference(visible: Bool) {
            let deadline = Date().addingTimeInterval(1)
            repeat {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, memberID) as? [[String: Any]]
                if (info?.first?[kCGWindowIsOnscreen as String] as? Bool == true) == visible { return }
            } while Date() < deadline
            failures.append("reference window did not reach expected compositor visibility")
        }
        waitForReference(visible: true)
        panel.showHeader(behind: memberID)
        if !panel.isVisible { failures.append("visible member has no header") }
        func checkMissionControlExclusion() {
            guard panel.collectionBehavior.contains(.transient), !panel.collectionBehavior.contains(.managed) else {
                failures.append("header is eligible for an independent Mission Control tile")
                return
            }
            let deadline = Date().addingTimeInterval(0.5)
            while hasMissionControlExclusion(panel) != true && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            if hasMissionControlExclusion(panel) != true {
                failures.append("header lost its native Mission Control exclusion")
            }
        }
        checkMissionControlExclusion()
        if let spaces = WindowSpaces.shared, spaces.canAssignHeaders, let desktop = spaces.desktop(memberID) {
            if spaces.desktop(CGWindowID(panel.windowNumber)) != desktop {
                failures.append("header did not join the reference window's desktop")
            }
            if spaces.isOrderedIn(memberID) != true { failures.append("visible reference is not reported as ordered in") }
        }
        // Move only the test-owned fixtures to an existing sibling desktop.
        // The user's active desktop and other applications never change.
        if let spaces = WindowSpaces.shared, spaces.canAssignHeaders,
           let home = spaces.desktop(memberID), let other = siblingDesktop(of: home) {
            if !spaces.assignHeader(member, to: other) {
                failures.append("could not assign the owned fixture to a sibling desktop")
            } else {
                desktopAssignmentCheck = "real sibling desktop assignment and restoration"
                waitForReference(visible: false)
                panel.reconcileSpaceVisibility()
                checkMissionControlExclusion()
                if spaces.desktop(CGWindowID(panel.windowNumber)) != other
                    || !panel.isVisible || !panel.ignoresMouseEvents {
                    failures.append("off-desktop header was hidden or detached from its reference")
                }
                NotificationCenter.default.post(name: NSApplication.willBecomeActiveNotification, object: NSApp)
                NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
                checkMissionControlExclusion()
                if spaces.desktop(CGWindowID(panel.windowNumber)) != other || !panel.isVisible {
                    failures.append("activation or Space notification removed the parked header")
                }
                if !spaces.assignHeader(member, to: home) { failures.append("could not restore the owned fixture's desktop") }
                waitForReference(visible: true)
                panel.reconcileSpaceVisibility()
                checkMissionControlExclusion()
                if spaces.desktop(CGWindowID(panel.windowNumber)) != home || panel.ignoresMouseEvents {
                    failures.append("header did not follow its reference back to the original desktop")
                }
            }
        }
        // Ordered-out references must still hide their headers immediately.
        member.orderOut(nil)
        waitForReference(visible: false)
        NotificationCenter.default.post(name: NSApplication.willBecomeActiveNotification, object: NSApp)
        if panel.isVisible || !panel.ignoresMouseEvents {
            failures.append("app activation left a header visible without its member")
        }
        panel.showHeader(behind: memberID)
        checkMissionControlExclusion()
        if panel.isVisible { failures.append("repeated ordering detached the header from its hidden member") }
        member.orderFront(nil)
        waitForReference(visible: true)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        if !panel.isVisible || panel.ignoresMouseEvents {
            failures.append("returning to the member's Space did not restore its header")
        }
        // The Space event can arrive before the destination is onscreen. No
        // focus event or 750 ms health poll should be needed to recover.
        member.orderOut(nil)
        waitForReference(visible: false)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        if panel.isVisible { failures.append("transition left a header on a desktop without its member") }
        let appearance = Timer(timeInterval: 0.08, repeats: false) { _ in
            MainActor.assumeIsolated { member.orderFront(nil) }
        }
        RunLoop.main.add(appearance, forMode: .common)
        let transitionDeadline = Date().addingTimeInterval(0.5)
        while !panel.isVisible && Date() < transitionDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        if !panel.isVisible || panel.ignoresMouseEvents {
            failures.append("delayed compositor visibility waited for the health poll to restore the header")
        }
        panel.showHeader(behind: CGWindowID.max)
        if panel.isVisible { failures.append("a missing reference window left an orphan header") }
        panel.showHeader(behind: memberID)
        panel.groupMinimized = true
        // Space and activation events must never undo group minimization.
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        if !panel.ignoresMouseEvents { failures.append("Space change restored a minimized header") }
        return failures
    }

    @MainActor private static func hasMissionControlExclusion(_ window: NSWindow) -> Bool? {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL) else { return nil }
        defer { dlclose(handle) }
        typealias Connection = @convention(c) () -> Int32
        typealias Tags = @convention(c) (Int32, UInt32, UnsafeMutablePointer<UInt64>, Int32) -> Int32
        guard let connection = dlsym(handle, "SLSMainConnectionID"),
              let symbol = dlsym(handle, "SLSGetWindowTags") else { return nil }
        let cid = unsafeBitCast(connection, to: Connection.self)()
        let read = unsafeBitCast(symbol, to: Tags.self)
        var tags: [UInt64] = [0, 0]
        guard tags.withUnsafeMutableBufferPointer({ read(cid, UInt32(window.windowNumber), $0.baseAddress!, 0x40) }) == 0 else { return nil }
        // A fade bit on its own does not exclude a managed/document window.
        // Both must match the native .transient policy published by AppKit.
        return tags[0] & 1 == 0 && tags[0] & (1 << 1) != 0
    }

    @MainActor private static func siblingDesktop(of home: UInt64) -> UInt64? {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL) else { return nil }
        defer { dlclose(handle) }
        typealias Connection = @convention(c) () -> Int32
        typealias Displays = @convention(c) (Int32) -> Unmanaged<CFArray>?
        guard let cidSymbol = dlsym(handle, "SLSMainConnectionID"),
              let displaysSymbol = dlsym(handle, "SLSCopyManagedDisplaySpaces") else { return nil }
        let cid = unsafeBitCast(cidSymbol, to: Connection.self)()
        let displays = unsafeBitCast(displaysSymbol, to: Displays.self)
        guard let result = displays(cid)?.takeRetainedValue() as? [[String: Any]] else { return nil }
        for display in result {
            guard let spaces = display["Spaces"] as? [[String: Any]],
                  spaces.contains(where: { ($0["id64"] as? NSNumber)?.uint64Value == home }) else { continue }
            return spaces.first(where: {
                ($0["type"] as? NSNumber)?.intValue == 0 && ($0["id64"] as? NSNumber)?.uint64Value != home
            }).flatMap { ($0["id64"] as? NSNumber)?.uint64Value }
        }
        return nil
    }

    @MainActor private static func checkInlineRename(in panel: VentanicaPanel) -> [String] {
        var failures: [String] = []
        let frame = panel.frame
        var result: String?
        var completions = 0
        func begin() -> TabNameEditor {
            result = "PENDING"
            let editor = TabNameEditor(name: "Título original", placeholder: "Título de ventana") {
                result = $0
                completions += 1
            }
            editor.frame = CGRect(x: 40, y: 4, width: 200, height: 18)
            panel.contentView?.addSubview(editor)
            panel.beginInlineEditing(editor)
            if !panel.canBecomeKey || !panel.isKeyWindow || panel.canBecomeMain {
                failures.append("inline editor cannot take temporary keyboard focus")
            }
            return editor
        }
        func checkEnded(_ description: String) {
            if panel.inlineEditor != nil || panel.canBecomeKey || panel.isKeyWindow || panel.frame != frame {
                failures.append(description)
            }
        }

        let saved = begin()
        if let text = saved.currentEditor() as? NSTextView {
            if text.selectedRange().length != (saved.stringValue as NSString).length {
                failures.append("renaming does not select the current title")
            }
            text.insertText("Proyecto ñ 🪟", replacementRange: text.selectedRange())
            text.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            if result != "Proyecto ñ 🪟" || completions != 1 || saved.superview != nil {
                failures.append("Return did not save the edited title exactly once")
            }
        } else { failures.append("inline editor has no native field editor") }
        checkEnded("saving leaves the header key or changes its frame")

        let cancelled = begin()
        if let text = cancelled.currentEditor() as? NSTextView {
            text.insertText("Descartar", replacementRange: text.selectedRange())
            text.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            if result != nil || completions != 2 { failures.append("Escape saved a cancelled rename") }
        }
        checkEnded("cancelling leaves the header key")

        let empty = begin()
        if let text = empty.currentEditor() as? NSTextView {
            text.insertText("", replacementRange: text.selectedRange())
            text.doCommand(by: #selector(NSResponder.insertTab(_:)))
            if result != "" { failures.append("empty names cannot be submitted") }
        }
        checkEnded("Tab leaves the editor active")

        let outside = begin()
        outside.stringValue = "Clic fuera"
        if let click = NSEvent.mouseEvent(with: .rightMouseDown, location: CGPoint(x: 350, y: 10), modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                          context: nil, eventNumber: 3, clickCount: 1, pressure: 1) {
            panel.sendEvent(click)
            if result != "Clic fuera" { failures.append("clicking outside did not save the rename") }
        }
        checkEnded("outside click leaves the editor active")

        let blurred = begin()
        blurred.stringValue = "Otra ventana"
        panel.resignKey()
        if result != "Otra ventana" { failures.append("losing keyboard focus did not save the rename") }
        checkEnded("focus loss leaves the header eligible for keyboard input")

        let removed = begin()
        removed.removeFromSuperview()
        removed.finish(commit: true)
        if completions != 6 { failures.append("removing an editor completed the rename more than once") }
        checkEnded("removing an editor leaves the header key")

        let minimized = begin()
        minimized.stringValue = "Sin terminar"
        panel.groupMinimized = true
        if result != nil || completions != 7 { failures.append("minimizing saved an unfinished rename") }
        panel.groupMinimized = false
        checkEnded("minimizing leaves the header key")
        return failures
    }

    @MainActor private static func checkDisplayLoop(for window: NSWindow) -> [String] {
        var failures: [String] = []
        var displayTicks = 0
        let loop = FrameUpdateLoop { displayTicks += 1; return true }
        loop.start(for: window)
        let displayDeadline = Date().addingTimeInterval(2)
        while displayTicks < 3 && Date() < displayDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        if displayTicks < 3 { failures.append("window display link did not deliver frames") }
        let beforeTracking = displayTicks
        let trackingDeadline = Date().addingTimeInterval(1)
        while displayTicks == beforeTracking && Date() < trackingDeadline {
            RunLoop.main.run(mode: .eventTracking, before: Date().addingTimeInterval(0.02))
        }
        if displayTicks == beforeTracking { failures.append("display link stopped during event tracking") }
        loop.stop()
        let stoppedTicks = displayTicks
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        if loop.isRunning || displayTicks != stoppedTicks { failures.append("display link kept running after stop") }

        var automaticTicks = 0
        let automaticLoop = FrameUpdateLoop { automaticTicks += 1; return false }
        automaticLoop.start(for: window)
        let automaticDeadline = Date().addingTimeInterval(1)
        while automaticLoop.isRunning && Date() < automaticDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        if automaticLoop.isRunning || automaticTicks != 1 { failures.append("display link ignored a completed tick") }
        // Keep processing main-loop events: idling must remove callbacks, not
        // merely make each callback do less work.
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        if automaticTicks != 1 { failures.append("idle display link still delivers callbacks") }
        automaticLoop.start(for: window)
        let wakeDeadline = Date().addingTimeInterval(1)
        while automaticLoop.isRunning && Date() < wakeDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        if automaticLoop.isRunning || automaticTicks != 2 { failures.append("idle display link did not wake for a new interaction") }

        var orphanTicks = 0
        var disposableLoop: FrameUpdateLoop? = FrameUpdateLoop { orphanTicks += 1; return true }
        let releasedLoop = { [weak disposableLoop] in disposableLoop }
        disposableLoop?.start(for: window)
        disposableLoop = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        if releasedLoop() != nil || orphanTicks != 0 { failures.append("display link retained its owner or ran after teardown") }
        return failures
    }
}
