import ApplicationServices
import Foundation
import CoreGraphics

// Each window has one serial worker and one pending (newest) layout. Windows
// in the same app must not wait for each other's AX replies during a drag.
nonisolated final class LiveWindowSynchronizer: @unchecked Sendable {
    struct Target: @unchecked Sendable {
        let id: CGWindowID
        let element: AXUIElement
        let pid: pid_t
    }
    struct Request: @unchecked Sendable {
        let frame: CGRect
        let mainScreenHeight: CGFloat
        let targets: [Target]
        let completion: (@Sendable (CGRect?) -> Void)?
    }

    typealias FrameWriter = @Sendable (CGRect, Target, CGFloat, WindowLayoutChanges) -> Bool
    typealias FrameReader = @Sendable (Target, CGFloat) -> CGRect?

    private let lock = NSLock()
    private var workers: [CGWindowID: Worker] = [:]
    private var enabled = true
    private let writeFrame: FrameWriter
    private let readFrame: FrameReader

    init(writeFrame: @escaping FrameWriter = { frame, target, height, changes in
             LiveWindowSynchronizer.writeFrame(frame, to: target, mainScreenHeight: height, changes: changes)
         }, readFrame: @escaping FrameReader = { target, height in
             LiveWindowSynchronizer.readFrame(target, mainScreenHeight: height)
         }) {
        self.writeFrame = writeFrame
        self.readFrame = readFrame
    }

    var isBusy: Bool {
        lock.lock()
        defer { lock.unlock() }
        return workers.values.contains { $0.isBusy }
    }

    func isBusy(for id: CGWindowID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return workers[id]?.isBusy ?? false
    }

    func submit(_ request: Request) {
        lock.lock()
        defer { lock.unlock() }
        guard enabled else { return }
        var byWindow = Dictionary(grouping: request.targets, by: \.id)
        // Empty layouts still serialize their completion (also used by checks).
        if byWindow.isEmpty { byWindow[0] = [] }
        // Release idle workers for windows no longer in the layout. Membership
        // changes pause/drain first; no detached window may keep pending writes.
        for id in Array(workers.keys) where byWindow[id] == nil && workers[id]?.isBusy == false {
            workers.removeValue(forKey: id)
        }
        let settlement = request.completion.map {
            Settlement(count: byWindow.count, anchorID: request.targets.first?.id ?? 0, completion: $0)
        }
        for (id, targets) in byWindow {
            let worker: Worker
            if let existing = workers[id] {
                worker = existing
            } else {
                worker = Worker(id: id, writeFrame: writeFrame, readFrame: readFrame)
                workers[id] = worker
            }
            let completion: (@Sendable (CGRect?) -> Void)?
            if let settlement {
                completion = { actual in settlement.finish(id: id, actual: actual) }
            } else { completion = nil }
            worker.submit(.init(frame: request.frame, mainScreenHeight: request.mainScreenHeight,
                                targets: targets, completion: completion))
        }
    }

    // Membership/restore operations must not race with an old drag request.
    func pause() {
        lock.lock()
        enabled = false
        let allWorkers = Array(workers.values)
        // Cancel every window before waiting for any IPC already in flight.
        for worker in allWorkers { worker.suspend() }
        lock.unlock()
        for worker in allWorkers { worker.drainAndClear() }
    }

    func resume() {
        lock.lock()
        enabled = true
        for worker in workers.values { worker.resume() }
        lock.unlock()
    }

    // External moves/resizes can return to the last frame we wrote. Forget
    // that cached write before submitting a correction to the native window.
    func invalidate(_ id: CGWindowID) {
        lock.lock()
        defer { lock.unlock() }
        workers[id]?.invalidate(id)
    }

    // Settling waits for all windows and respects the largest accepted size.
    // The selected window supplies the origin, regardless of completion order.
    nonisolated private final class Settlement: @unchecked Sendable {
        private let lock = NSLock()
        private var remaining: Int
        private var frames: [CGWindowID: CGRect] = [:]
        private let anchorID: CGWindowID
        private let completion: @Sendable (CGRect?) -> Void

        init(count: Int, anchorID: CGWindowID, completion: @escaping @Sendable (CGRect?) -> Void) {
            remaining = count
            self.anchorID = anchorID
            self.completion = completion
        }

        func finish(id: CGWindowID, actual: CGRect?) {
            lock.lock()
            frames[id] = actual
            remaining -= 1
            let finished = remaining == 0
            var combined = frames[anchorID]
            if var result = combined {
                for frame in frames.values {
                    result.size.width = max(result.width, frame.width)
                    result.size.height = max(result.height, frame.height)
                }
                combined = result
            }
            lock.unlock()
            if finished { completion(combined) }
        }
    }

    nonisolated private final class Worker: @unchecked Sendable {
        private let queue: DispatchQueue
        private let lock = NSLock()
        private var pending: Request?
        private var running = false
        private var enabled = true
        private var generation = 0
        private var invalidated = Set<CGWindowID>()
        private var applied: [CGWindowID: CGRect] = [:] // serial queue only
        private let writeFrame: FrameWriter
        private let readFrame: FrameReader

        init(id: CGWindowID, writeFrame: @escaping FrameWriter, readFrame: @escaping FrameReader) {
            queue = DispatchQueue(label: "dev.ventanicas.window-layout.\(id)", qos: .userInteractive)
            self.writeFrame = writeFrame
            self.readFrame = readFrame
        }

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

        func suspend() {
            lock.lock()
            enabled = false
            generation += 1
            pending = nil
            lock.unlock()
        }

        func drainAndClear() { queue.sync { applied.removeAll() } }

        func resume() {
            lock.lock()
            enabled = true
            lock.unlock()
        }

        func invalidate(_ id: CGWindowID) {
            // A continuous stream of frames can keep drain() on the queue.
            // Consume invalidations with the next layout instead of queueing
            // behind the entire gesture.
            lock.lock()
            invalidated.insert(id)
            lock.unlock()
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
                let forget = invalidated
                invalidated.removeAll()
                lock.unlock()

                for id in forget { applied.removeValue(forKey: id) }
                for target in request.targets {
                    guard isCurrent(requestGeneration) else { break }
                    apply(request.frame, to: target, mainScreenHeight: request.mainScreenHeight)
                }
                if let completion = request.completion, isCurrent(requestGeneration) {
                    var actual = request.targets.first.flatMap { readFrame($0, request.mainScreenHeight) }
                    // The largest app-enforced minimum must fit too, even if that
                    // app is behind the selected tab. Read only after settling.
                    for target in request.targets.dropFirst() {
                        if let other = readFrame(target, request.mainScreenHeight), var combined = actual {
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
            let previous = applied[target.id]
            let changes = WindowLayoutChanges(from: previous, to: frame)
            guard changes.moves || changes.resizes else { return }
            if writeFrame(frame, target, mainScreenHeight, changes) { applied[target.id] = frame }
        }
    }

    static func writeFrame(_ frame: CGRect, to target: Target, mainScreenHeight: CGFloat,
                           changes: WindowLayoutChanges) -> Bool {
        // A slow/nonresponding app must not stall the UI or build a backlog.
        AXUIElementSetMessagingTimeout(target.element, 0.05)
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
        return successful
    }

    static func readFrame(_ target: Target, mainScreenHeight: CGFloat) -> CGRect? {
        let element = target.element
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
