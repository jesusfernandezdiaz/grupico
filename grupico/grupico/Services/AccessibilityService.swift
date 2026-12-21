import AppKit
import ApplicationServices
import OSLog

@MainActor
final class AccessibilityService {
    private let restorationLogger = Logger(subsystem: "dev.ventanicas.mac", category: "Restoration")
    init() {
        // Bound cross-process waits, including descendant elements, when an app hangs.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
    }

    var isTrusted: Bool { AXIsProcessTrusted() }
    var mainScreenHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    func requestAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
        return result
    }

    func frame(_ element: AXUIElement) -> CGRect? {
        guard let position = value(element, kAXPositionAttribute),
              let size = value(element, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return nil }
        return WindowGeometry.flip(CGRect(origin: point, size: dimensions), mainScreenHeight: mainScreenHeight)
    }

    func requestClose(_ window: ManagedWindow) -> Bool {
        guard let button = value(window.element, kAXCloseButtonAttribute),
              CFGetTypeID(button) == AXUIElementGetTypeID() else { return false }
        let result = AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
        // A save dialog can keep the target app busy beyond the AX timeout.
        return result == .success || result == .cannotComplete
    }

    func isMinimized(_ window: ManagedWindow) -> Bool {
        value(window.element, kAXMinimizedAttribute) as? Bool ?? false
    }

    func windowTitle(_ window: ManagedWindow) -> String? {
        value(window.element, kAXTitleAttribute) as? String
    }

    func isFocused(_ window: ManagedWindow) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid,
              let focused = value(AXUIElementCreateApplication(window.pid), kAXFocusedWindowAttribute) else { return false }
        return CFEqual(focused, window.element)
    }

    func focusedWindow(in windows: [ManagedWindow]) -> ManagedWindow? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              windows.contains(where: { $0.pid == pid }) else { return nil }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.05)
        guard let focused = value(application, kAXFocusedWindowAttribute) else { return nil }
        return windows.first { $0.pid == pid && CFEqual($0.element, focused) }
    }

    // Read current compositor geometry during a native app drag. This avoids
    // synchronous AX position + size requests on every display tick.
    func windowServerFrame(_ window: ManagedWindow) -> CGRect? {
        if let frame = WindowServerMonitor.shared.frame(of: .init(id: window.id, pid: window.pid)) {
            return WindowGeometry.flip(frame, mainScreenHeight: mainScreenHeight)
        }
        guard let entries = CGWindowListCopyWindowInfo(.optionIncludingWindow, window.id) as? [[String: Any]],
              let entry = entries.first,
              entry[kCGWindowNumber as String] as? CGWindowID == window.id,
              entry[kCGWindowOwnerPID as String] as? pid_t == window.pid,
              entry[kCGWindowIsOnscreen as String] as? Bool == true,
              let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds),
              !rect.isNull, !rect.isInfinite, rect.width > 0, rect.height > 0 else { return nil }
        return WindowGeometry.flip(rect, mainScreenHeight: mainScreenHeight)
    }

    func isAlive(_ window: ManagedWindow) -> Bool {
        // A transient cannotComplete is not evidence that the user closed a window.
        guard NSRunningApplication(processIdentifier: window.pid)?.isTerminated == false else { return false }
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(window.element, kAXRoleAttribute as CFString, &result) != .invalidUIElement
    }

    func missingWindows(_ windows: [ManagedWindow]) -> Set<CGWindowID> {
        let unreachable = windows.filter { !isAlive($0) }
        // Include hidden, minimized and off-Space windows. Read actual numeric
        // IDs from WindowServer, without bridging IDs to CFArray object pointers.
        guard !unreachable.isEmpty,
              let entries = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]],
              !entries.isEmpty else { return [] }
        var missing = Set<CGWindowID>()
        for window in unreachable {
            let exists = entries.contains {
                $0[kCGWindowNumber as String] as? CGWindowID == window.id &&
                $0[kCGWindowOwnerPID as String] as? pid_t == window.pid
            }
            if !exists { missing.insert(window.id) }
        }
        return missing
    }

    // A failed AX query is inconclusive, even when WindowServer has lost the ID.
    func absentFromApplication(_ window: ManagedWindow) -> Bool {
        guard let windows = applicationWindows(window.pid) else { return false }
        return !windows.contains { CFEqual($0, window.element) }
    }

    func applicationWindows(_ pid: pid_t) -> [AXUIElement]? {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.05)
        return value(application, kAXWindowsAttribute) as? [AXUIElement]
    }

    func canManage(_ window: ManagedWindow) -> Bool {
        guard value(window.element, "AXFullScreen") as? Bool != true else { return false }
        return [kAXPositionAttribute, kAXSizeAttribute].allSatisfy { attribute in
            var settable = DarwinBoolean(false)
            return AXUIElementIsAttributeSettable(window.element, attribute as CFString, &settable) == .success && settable.boolValue
        }
    }

    @discardableResult
    func setMinimized(_ minimized: Bool, _ window: ManagedWindow) -> Bool {
        AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString,
                                     minimized ? kCFBooleanTrue : kCFBooleanFalse) == .success
    }

    @discardableResult
    func ensureVisible(_ window: ManagedWindow) -> Bool {
        !isMinimized(window) || setMinimized(false, window)
    }

    @discardableResult
    func setFrame(_ frame: CGRect, _ window: ManagedWindow) -> Bool {
        let axFrame = WindowGeometry.flip(frame, mainScreenHeight: mainScreenHeight)
        var point = axFrame.origin
        var size = axFrame.size
        guard let positionValue = AXValueCreate(.cgPoint, &point), let sizeValue = AXValueCreate(.cgSize, &size) else { return false }
        let moved = AXUIElementSetAttributeValue(window.element, kAXPositionAttribute as CFString, positionValue)
        let resized = AXUIElementSetAttributeValue(window.element, kAXSizeAttribute as CFString, sizeValue)
        // Some apps shift their origin as a side effect of resizing.
        _ = AXUIElementSetAttributeValue(window.element, kAXPositionAttribute as CFString, positionValue)
        return moved == .success && resized == .success
    }

    func raise(_ window: ManagedWindow, activating: Bool = true, focusing: Bool = true) {
        let application = AXUIElementCreateApplication(window.pid)
        if activating {
            if let running = NSRunningApplication(processIdentifier: window.pid) {
                if NSApp.isActive { NSApp.yieldActivation(to: running) }
                running.activate()
            }
            // A nonactivating header can be clicked while another app owns
            // activation. Raising a window alone does not give it keyboard focus.
            _ = AXUIElementSetAttributeValue(application, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        }
        if focusing && (activating || NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid) {
            _ = AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
            var settable = DarwinBoolean(false)
            if AXUIElementIsAttributeSettable(application, kAXFocusedWindowAttribute as CFString, &settable) == .success,
               settable.boolValue {
                _ = AXUIElementSetAttributeValue(application, kAXFocusedWindowAttribute as CFString, window.element)
            }
            _ = AXUIElementSetAttributeValue(window.element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        }
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
    }

    @discardableResult
    func restore(_ window: ManagedWindow, timeout: Float = 0.5) -> Bool {
        // The live layout worker uses 50 ms. Restoration must not inherit that
        // drag-specific timeout when restoring inactive or off-desktop apps.
        AXUIElementSetMessagingTimeout(window.element, timeout)
        defer { AXUIElementSetMessagingTimeout(window.element, 0.25) }
        guard isAlive(window) else { return true }
        let result = WindowRestoration.restore(frame: window.originalFrame, minimized: window.originallyMinimized,
            readFrame: { self.frame(window.element) },
            readMinimized: { self.value(window.element, kAXMinimizedAttribute) as? Bool },
            writeFrame: { _ = self.setFrame($0, window) },
            writeMinimized: { _ = self.setMinimized($0, window) })
        if result != .restored {
            restorationLogger.error("Restoration failed: window=\(window.id) pid=\(window.pid) reason=\(result.rawValue, privacy: .public)")
        }
        return result == .restored
    }

    func topWindowID(at point: CGPoint, excluding excludedID: CGWindowID) -> CGWindowID? {
        guard let entries = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for entry in entries {
            guard entry[kCGWindowLayer as String] as? Int == 0,
                  let id = entry[kCGWindowNumber as String] as? CGWindowID, id != excludedID,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  WindowGeometry.flip(rect, mainScreenHeight: mainScreenHeight).contains(point) else { continue }
            return id
        }
        return nil
    }

    func frontToBackWindowIDs() -> [CGWindowID] {
        guard let entries = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard entry[kCGWindowLayer as String] as? Int == 0,
                  (entry[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
            return entry[kCGWindowNumber as String] as? CGWindowID
        }
    }

    // Window-server metadata gives front-to-back order without recording screen contents.
    // Current-desktop hit testing matches AX windows by geometry. All-desktop
    // grouping uses exact read-only IDs because frames repeat across desktops.
    func visibleWindows(at point: CGPoint? = nil, excluding excludedID: CGWindowID? = nil, firstOnly: Bool = false,
                        forPIDs targetPIDs: Set<pid_t>? = nil, allSpaces: Bool = false) -> [ManagedWindow] {
        let options: CGWindowListOption = allSpaces ? [.optionAll, .excludeDesktopElements] : [.optionOnScreenOnly, .excludeDesktopElements]
        guard isTrusted,
              let entries = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        var appWindows: [pid_t: [AXUIElement]] = [:]
        var result: [ManagedWindow] = []
        for entry in entries {
            guard let pid = entry[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  targetPIDs?.contains(pid) != false,
                  entry[kCGWindowLayer as String] as? Int == 0,
                  let id = entry[kCGWindowNumber as String] as? CGWindowID,
                  id != excludedID,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let cgFrame = CGRect(dictionaryRepresentation: bounds),
                  cgFrame.width > 120, cgFrame.height > 80,
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                  !allSpaces || !app.isHidden else { continue }
            let expected = WindowGeometry.flip(cgFrame, mainScreenHeight: mainScreenHeight)
            if let point, !expected.contains(point) { continue }
            if appWindows[pid] == nil {
                let application = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(application, 0.2)
                appWindows[pid] = value(application, kAXWindowsAttribute) as? [AXUIElement] ?? []
            }
            guard let element = appWindows[pid]?.first(where: { element in
                // Two windows from one app may have identical bounds. Assign
                // each AX element once instead of repeatedly matching the first.
                guard !result.contains(where: { CFEqual($0.element, element) }),
                      value(element, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole else { return false }
                if allSpaces {
                    // Identical bounds on different desktops must never bind
                    // one desktop's CG window to another desktop's AX element.
                    return WindowSpaces.shared?.windowID(element) == id
                }
                guard let actual = frame(element) else { return false }
                return abs(actual.minX - expected.minX) < 3 && abs(actual.minY - expected.minY) < 3
                    && abs(actual.width - expected.width) < 3 && abs(actual.height - expected.height) < 3
            }) else { continue }
            result.append(ManagedWindow(id: id, element: element, pid: pid,
                                        appName: app.localizedName ?? "App", title: value(element, kAXTitleAttribute) as? String ?? "",
                                        originalFrame: expected, originallyMinimized: value(element, kAXMinimizedAttribute) as? Bool ?? false))
            if firstOnly { return result }
        }
        return result
    }
}
