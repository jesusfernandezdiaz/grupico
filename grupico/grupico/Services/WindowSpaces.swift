import CoreGraphics
import ApplicationServices
import Foundation
import Darwin

/// Optional read-only desktop membership. Foreign windows are moved/resized
/// only through AX; this boundary never changes a window's Space.
@MainActor
struct WindowSpaces {
    static let shared = load()
    let desktop: (CGWindowID) -> UInt64?
    let windowID: (AXUIElement) -> CGWindowID?

    private static func load() -> Self? {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: type) }
        }
        typealias Connection = @convention(c) () -> Int32
        typealias Spaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
        typealias SpaceType = @convention(c) (Int32, UInt64) -> Int32
        typealias AXWindowID = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> Int32
        guard let connection = symbol("SLSMainConnectionID", Connection.self),
              let spaces = symbol("SLSCopySpacesForWindows", Spaces.self),
              let spaceType = symbol("SLSSpaceGetType", SpaceType.self),
              let axHandle = dlopen(nil, RTLD_LAZY),
              let axSymbol = dlsym(axHandle, "_AXUIElementGetWindow") else { return nil }
        let axWindowID = unsafeBitCast(axSymbol, to: AXWindowID.self)
        let cid = connection()
        guard cid != 0 else { return nil }
        return Self(desktop: { windowID in
            let ids = [NSNumber(value: windowID)] as CFArray
            guard let result = spaces(cid, 7, ids)?.takeRetainedValue() as? [NSNumber],
                  result.count == 1, let space = result.first?.uint64Value,
                  space != 0, spaceType(cid, space) == 0 else { return nil }
            // Full-screen and sticky windows cannot form an unambiguous desktop group.
            return space
        }, windowID: { element in
            var id: CGWindowID = 0
            guard axWindowID(element, &id) == 0, id != 0 else { return nil }
            return id
        })
    }
}
