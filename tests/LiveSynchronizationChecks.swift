import Foundation
import CoreGraphics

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
        print("Live checks passed: move-only updates, resizing, actual stack anchoring, coalescing 500 positions, pause/resume.")
    }
}
