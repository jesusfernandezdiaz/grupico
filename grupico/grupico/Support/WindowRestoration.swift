import CoreGraphics

/// Verify the resulting state: AX can report a failed/timed-out write even
/// when the app applied it, or reject a redundant write to an unchanged value.
enum WindowRestoration {
    enum Result: String {
        case restored, unreadableState, cannotUnminimize, geometryMismatch, minimizationMismatch
    }

    static func matches(_ actual: CGRect?, _ expected: CGRect) -> Bool {
        guard let actual else { return false }
        return abs(actual.minX - expected.minX) <= 2 && abs(actual.minY - expected.minY) <= 2
            && abs(actual.width - expected.width) <= 2 && abs(actual.height - expected.height) <= 2
    }

    static func restore(frame: CGRect, minimized: Bool,
                        readFrame: () -> CGRect?, readMinimized: () -> Bool?,
                        writeFrame: (CGRect) -> Void, writeMinimized: (Bool) -> Void) -> Result {
        guard let initialMinimized = readMinimized() else { return .unreadableState }
        if initialMinimized, !minimized || !matches(readFrame(), frame) {
            writeMinimized(false)
            guard readMinimized() == false else { return .cannotUnminimize }
        }
        var positioned = matches(readFrame(), frame)
        if !positioned {
            writeFrame(frame)
            positioned = matches(readFrame(), frame)
        }
        // Restore minimization even if geometry failed, so a failed attempt
        // does not leave a previously minimized window exposed.
        if readMinimized() != minimized { writeMinimized(minimized) }
        guard readMinimized() == minimized else { return .minimizationMismatch }
        return positioned ? .restored : .geometryMismatch
    }
}
