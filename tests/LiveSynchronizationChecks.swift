import Foundation
import CoreGraphics
import ApplicationServices

private final class Results: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Int] = []
    func append(_ value: Int) { lock.lock(); values.append(value); lock.unlock() }
    var snapshot: [Int] { lock.lock(); defer { lock.unlock() }; return values }
}

@main
enum LiveSynchronizationChecks {
    static func main() {
        var tracker = WindowClosureTracker<Int>()
        for _ in 0..<3 { precondition(tracker.confirmed(missing: [1, 2]).isEmpty) }
        precondition(tracker.confirmed(missing: []).isEmpty)
        for _ in 0..<3 { precondition(tracker.confirmed(missing: [1, 2]).isEmpty) }
        precondition(tracker.confirmed(missing: [2]) == [2])
        precondition(tracker.confirmed(missing: [1]).isEmpty)

        let initial = CGRect(x: 100, y: 200, width: 800, height: 600)
        let moving = WindowLayoutChanges(from: initial, to: initial.offsetBy(dx: 20, dy: 15))
        precondition(moving.moves && !moving.resizes, "Dragging must not send AX size writes")
        let same = WindowLayoutChanges(from: initial, to: initial)
        precondition(!same.moves && !same.resizes, "Unchanged frames must not send IPC")
        let resizing = WindowLayoutChanges(from: initial, to: CGRect(x: 100, y: 200, width: 900, height: 650))
        precondition(!resizing.moves && resizing.resizes)

        let order = [30, 99, 10, 20, 40] // front to back, tab order differs
        let bottom = WindowOrder.bottomMember(in: order, members: Set([10, 20, 30]))
        precondition(bottom == 20, "Frame must follow real stacking, not stale tab history")
        precondition(WindowOrder.isImmediatelyBehind(40, anchor: 20, in: order))
        precondition(!WindowOrder.isImmediatelyBehind(99, anchor: 20, in: order))
        precondition(WindowOrder.bottomMember(in: [99], members: Set([10])) == nil)

        // Clicking a selected member can leave an unrelated app between that
        // window and its old header. Anchor above that app, not to a stale member.
        let members: Set<Int> = [10, 20]
        precondition(WindowOrder.headerAnchor(in: [10, 99, 20, 40], selected: 10,
                                               members: members, header: 40) == 10)
        precondition(WindowOrder.headerAnchor(in: [10, 20, 99, 40], selected: 10,
                                               members: members, header: 40) == 20)
        precondition(WindowOrder.headerAnchor(in: [40, 10, 20, 99], selected: 10,
                                               members: members, header: 40) == 20)
        precondition(WindowOrder.headerAnchor(in: [99, 10, 20, 40], selected: 10,
                                               members: members, header: 40) == nil,
                     "A background group's header must not cover the active app")
        precondition(WindowOrder.headerAnchor(in: [20, 10, 99, 40], selected: 10,
                                               members: members, header: 40) == nil,
                     "Wait for focus and real stacking to agree")

        let worker = LiveWindowSynchronizer()
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let completed = DispatchSemaphore(value: 0)
        let resumed = DispatchSemaphore(value: 0)
        let results = Results()
        worker.submit(.init(frame: initial, mainScreenHeight: 1080, targets: [], completion: { _ in
            results.append(0)
            entered.signal()
            precondition(release.wait(timeout: .now() + 5) == .success)
        }))
        precondition(entered.wait(timeout: .now() + 2) == .success)
        // Model a slow app while hundreds of newer drag positions arrive.
        for value in 1...500 {
            worker.submit(.init(frame: initial.offsetBy(dx: CGFloat(value), dy: 0), mainScreenHeight: 1080,
                                targets: [], completion: { _ in
                results.append(value)
                if value == 500 { completed.signal() }
            }))
        }
        release.signal()
        precondition(completed.wait(timeout: .now() + 2) == .success)
        worker.pause()
        precondition(results.snapshot == [0, 500], "Slow apps must not accumulate old drag positions")
        worker.submit(.init(frame: initial, mainScreenHeight: 1080, targets: [], completion: { _ in results.append(501) }))
        worker.resume()
        worker.submit(.init(frame: initial, mainScreenHeight: 1080, targets: [], completion: { _ in
            results.append(502)
            resumed.signal()
        }))
        precondition(resumed.wait(timeout: .now() + 2) == .success)
        worker.pause()
        precondition(results.snapshot == [0, 500, 502], "Paused workers must not overwrite restored/detached windows")
        checkIndependentWindows(initial, sameApp: false)
        checkIndependentWindows(initial, sameApp: true)
        checkPerWindowSerialization(initial)
        print("Live checks passed: move-only updates, stack anchoring, per-window coalescing, same-app window independence, settlement and pause/resume.")
    }

    private static func checkIndependentWindows(_ initial: CGRect, sameApp: Bool) {
        let slow = LiveWindowSynchronizer.Target(id: 1, element: AXUIElementCreateApplication(100), pid: 100)
        let fastPID: pid_t = sameApp ? 100 : 200
        let fast = LiveWindowSynchronizer.Target(id: 2, element: AXUIElementCreateApplication(fastPID), pid: fastPID)
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let fastStarted = DispatchSemaphore(value: 0)
        let fastCaughtUp = DispatchSemaphore(value: 0)
        let settled = DispatchSemaphore(value: 0)
        let slowWrites = Results()
        let fastWrites = Results()
        let worker = LiveWindowSynchronizer(writeFrame: { frame, target, _, changes in
            let value = Int(frame.minX - initial.minX)
            if target.id == slow.id {
                slowWrites.append(value)
                if value == 0 {
                    entered.signal()
                    precondition(release.wait(timeout: .now() + 5) == .success)
                }
            } else {
                fastWrites.append(value)
                if value == 0 { fastStarted.signal() }
                if value == 500 { fastCaughtUp.signal() }
            }
            if value != 0 { precondition(!changes.resizes, "Move-only layouts must keep skipping size IPC") }
            return true
        }, readFrame: { target, _ in
            // The first target (slow) supplies the origin, the other app a larger minimum size.
            target.id == slow.id ? initial : CGRect(x: 999, y: 999, width: 1000, height: 700)
        })
        worker.submit(.init(frame: initial, mainScreenHeight: 1080, targets: [slow, fast], completion: nil))
        precondition(entered.wait(timeout: .now() + 2) == .success)
        precondition(fastStarted.wait(timeout: .now() + 2) == .success, "One blocked window must not block a sibling, including in the same app")
        precondition(worker.isBusy(for: slow.id))
        precondition(!worker.isBusy(for: 999), "An unrelated window must not wait for the slow app")

        for value in 1...500 {
            let completion: (@Sendable (CGRect?) -> Void)?
            if value == 500 {
                completion = { actual in
                    precondition(actual == CGRect(origin: initial.origin, size: CGSize(width: 1000, height: 700)),
                                 "Settlement must preserve the selected origin and every app's minimum size")
                    settled.signal()
                }
            } else { completion = nil }
            worker.submit(.init(frame: initial.offsetBy(dx: CGFloat(value), dy: 0), mainScreenHeight: 1080,
                                targets: [slow, fast], completion: completion))
        }
        precondition(fastCaughtUp.wait(timeout: .now() + 2) == .success,
                     "The fast window must reach the newest position while a sibling is still blocked")
        precondition(settled.wait(timeout: .now()) == .timedOut, "Settlement must wait for every app")
        release.signal()
        precondition(settled.wait(timeout: .now() + 2) == .success)
        let fastWriteCount = fastWrites.snapshot.count
        let unchanged = DispatchSemaphore(value: 0)
        worker.submit(.init(frame: initial.offsetBy(dx: 500, dy: 0), mainScreenHeight: 1080,
                            targets: [slow, fast], completion: { _ in unchanged.signal() }))
        precondition(unchanged.wait(timeout: .now() + 2) == .success)
        worker.pause()
        precondition(slowWrites.snapshot == [0, 500], "A slow app must discard all intermediate positions")
        precondition(fastWrites.snapshot.last == 500)
        precondition(fastWrites.snapshot.count == fastWriteCount, "Unchanged frames must not create additional AX writes")
    }

    private static func checkPerWindowSerialization(_ initial: CGRect) {
        let first = LiveWindowSynchronizer.Target(id: 10, element: AXUIElementCreateApplication(300), pid: 300)
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let completed = DispatchSemaphore(value: 0)
        let writes = Results()
        let worker = LiveWindowSynchronizer(writeFrame: { _, target, _, _ in
            writes.append(Int(target.id))
            if target.id == first.id, writes.snapshot == [10] {
                entered.signal()
                precondition(release.wait(timeout: .now() + 5) == .success)
            }
            return true
        }, readFrame: { _, _ in initial })
        worker.submit(.init(frame: initial, mainScreenHeight: 1080, targets: [first], completion: nil))
        precondition(entered.wait(timeout: .now() + 2) == .success)
        precondition(writes.snapshot == [10])
        worker.invalidate(first.id)
        worker.submit(.init(frame: initial, mainScreenHeight: 1080, targets: [first], completion: { _ in
            completed.signal()
        }))
        precondition(completed.wait(timeout: .now()) == .timedOut, "Writes to one window must never overlap")
        release.signal()
        precondition(completed.wait(timeout: .now() + 2) == .success)
        worker.pause()
        precondition(writes.snapshot == [10, 10], "Invalidation must take effect before the next layout, even inside a busy drain")
    }
}
