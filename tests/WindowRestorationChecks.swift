import CoreGraphics

@main
struct WindowRestorationChecks {
    static func main() {
        let original = CGRect(x: 40, y: 80, width: 800, height: 600)
        let grouped = CGRect(x: 100, y: 120, width: 640, height: 480)
        var actual: CGRect? = original
        var minimized: Bool? = false
        var writes = 0
        var minimizationWrites: [Bool] = []
        var acceptsFrame = true
        var acceptsMinimization = true
        var shiftsFrameOnUnminimize = false
        func restore(originallyMinimized: Bool = false) -> WindowRestoration.Result {
            WindowRestoration.restore(frame: original, minimized: originallyMinimized,
                readFrame: { actual }, readMinimized: { minimized },
                writeFrame: { frame in
                    writes += 1
                    if acceptsFrame { actual = frame }
                }, writeMinimized: { value in
                    minimizationWrites.append(value)
                    if acceptsMinimization {
                        minimized = value
                        if !value, shiftsFrameOnUnminimize { actual = grouped }
                    }
                })
        }

        // Apps may reject redundant writes; no operation is needed at all.
        precondition(restore() == .restored && writes == 0 && minimizationWrites.isEmpty)
        actual = original.offsetBy(dx: 1, dy: -1)
        precondition(restore() == .restored && writes == 0)
        minimized = true
        precondition(restore(originallyMinimized: true) == .restored && minimizationWrites.isEmpty)

        // Success depends on the resulting state, not the setter's AX status.
        actual = grouped
        minimized = false
        precondition(restore() == .restored && writes == 1 && actual == original)
        actual = grouped
        minimized = true
        precondition(restore() == .restored && minimized == false && minimizationWrites == [false])
        actual = original
        minimized = true
        shiftsFrameOnUnminimize = true
        precondition(restore() == .restored && actual == original)
        shiftsFrameOnUnminimize = false

        // A genuine refusal remains detectable for manual recovery operations.
        actual = grouped
        acceptsFrame = false
        precondition(restore() == .geometryMismatch && actual == grouped)
        minimized = true
        precondition(restore(originallyMinimized: true) == .geometryMismatch && minimized == true)
        precondition(minimizationWrites.suffix(2) == [false, true])
        acceptsMinimization = false
        precondition(restore() == .cannotUnminimize)
        actual = original
        minimized = false
        precondition(restore(originallyMinimized: true) == .minimizationMismatch)
        minimized = nil
        precondition(restore() == .unreadableState)
        minimized = false
        actual = nil
        precondition(restore() == .geometryMismatch)
        print("Restoration checks passed: unchanged windows, rounding, read-back verification, minimized windows and genuine failures.")
    }
}
