import CoreGraphics

nonisolated struct WindowLayoutChanges {
    let moves: Bool
    let resizes: Bool

    init(from previous: CGRect?, to next: CGRect) {
        moves = previous?.origin != next.origin
        resizes = previous?.size != next.size
    }
}
