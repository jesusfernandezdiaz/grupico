import Foundation
import CoreGraphics

nonisolated struct TabDragPayload: Equatable, Sendable {
    let sessionID: UUID
    let sourceGroupID: UUID
    let windowID: CGWindowID
}

nonisolated enum TabInsertionPoint: Equatable, Sendable {
    case before(CGWindowID)
    case end
}
