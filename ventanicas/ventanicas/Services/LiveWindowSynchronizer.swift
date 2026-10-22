import ApplicationServices
import Foundation
import CoreGraphics

// A dedicated serial worker keeps AX IPC off AppKit's event-tracking thread.
// There is at most one in-flight layout and one pending (the newest) layout.
nonisolated final class LiveWindowSynchronizer: @unchecked Sendable {
    struct Target: @unchecked Sendable {
        let id: CGWindowID
        let element: AXUIElement
    }
    struct Request: @unchecked Sendable {
        let frame: CGRect
        let mainScreenHeight: CGFloat
        let targets: [Target]
        let completion: (@Sendable (CGRect?) -> Void)?
    }

    private let queue = DispatchQueue(label: "dev.ventanicas.window-layout", qos: .userInteractive)
    private let lock = NSLock()
    private var pending: Request?
    private var running = false
    private var enabled = true
    private var generation = 0
    private var applied: [CGWindowID: CGRect] = [:] // serial queue only

    var isBusy: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    func submit(_ request: Request) {
        lock.lock()
        guard enabled else { lock.unlock(); return }
        pending = request
        let start = !running
        running = true
        lock.unlock()
        if start { queue.async { [self] in drain() } }
    }

    // Membership/restore operations must not race with an old drag request.
    func pause() {
        lock.lock()
        enabled = false
        generation += 1
        pending = nil
        lock.unlock()
        queue.sync { applied.removeAll() }
    }

    func resume() {
        lock.lock()
        enabled = true
        lock.unlock()
    }

    // External moves/resizes can return to the last frame we wrote. Forget
    // that cached write before submitting a correction to the native window.
    func invalidate(_ id: CGWindowID) {
        queue.async { [self] in applied.removeValue(forKey: id) }
    }

    private func drain() {
        while true {
            lock.lock()
            guard enabled, let request = pending else {
                pending = nil
                running = false
                lock.unlock()
                return
            }
            pending = nil
            let requestGeneration = generation
            lock.unlock()

            for target in request.targets {
                guard isCurrent(requestGeneration) else { break }
                apply(request.frame, to: target, mainScreenHeight: request.mainScreenHeight)
            }
            if let completion = request.completion, isCurrent(requestGeneration) {
                var actual = request.targets.first.flatMap { readFrame($0.element, mainScreenHeight: request.mainScreenHeight) }
                // The largest app-enforced minimum must fit too, even if that
                // app is behind the selected tab. Read only after settling.
                for target in request.targets.dropFirst() {
                    if let other = readFrame(target.element, mainScreenHeight: request.mainScreenHeight), var combined = actual {
                        combined.size.width = max(combined.width, other.width)
                        combined.size.height = max(combined.height, other.height)
                        actual = combined
                    }
                }
                completion(actual)
            }
        }
    }

    private func isCurrent(_ expectedGeneration: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return enabled && generation == expectedGeneration
    }

    private func apply(_ frame: CGRect, to target: Target, mainScreenHeight: CGFloat) {
        // A slow/nonresponding app must not stall the whole UI or build a backlog.
        AXUIElementSetMessagingTimeout(target.element, 0.05)
        let previous = applied[target.id]
        let changes = WindowLayoutChanges(from: previous, to: frame)
        guard changes.moves || changes.resizes else { return }
        let axFrame = WindowGeometry.flip(frame, mainScreenHeight: mainScreenHeight)
        var successful = true
        if changes.resizes {
            var size = axFrame.size
            if let value = AXValueCreate(.cgSize, &size) {
                successful = AXUIElementSetAttributeValue(target.element, kAXSizeAttribute as CFString, value) == .success
            } else { successful = false }
        }
        if changes.moves || changes.resizes {
            var position = axFrame.origin
            if let value = AXValueCreate(.cgPoint, &position) {
                successful = AXUIElementSetAttributeValue(target.element, kAXPositionAttribute as CFString, value) == .success && successful
            } else { successful = false }
        }
        if successful { applied[target.id] = frame }
    }

    private func readFrame(_ element: AXUIElement, mainScreenHeight: CGFloat) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let positionValue, let sizeValue,
              CFGetTypeID(positionValue) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        return WindowGeometry.flip(CGRect(origin: position, size: size), mainScreenHeight: mainScreenHeight)
    }
}
