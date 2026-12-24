import AppKit
import CoreGraphics
import ApplicationServices
import Foundation
import Darwin

/// Optional desktop membership. Only our own header windows may be assigned
/// to a Space; foreign window membership remains read-only.
@MainActor
struct WindowSpaces {
    static let shared = load()
    let desktop: (CGWindowID) -> UInt64?
    let windowID: (AXUIElement) -> CGWindowID?
    let isOrderedIn: (CGWindowID) -> Bool?
    private let assignDesktop: ((CGWindowID, UInt64) -> Bool)?

    var canAssignHeaders: Bool { assignDesktop != nil }

    func assignHeader(_ header: NSWindow, to desktop: UInt64) -> Bool {
        guard header.windowNumber > 0,
              NSApp.window(withWindowNumber: header.windowNumber) === header else { return false }
        return assignDesktop?(CGWindowID(header.windowNumber), desktop) ?? false
    }

    private static func load() -> Self? {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: type) }
        }
        typealias Connection = @convention(c) () -> Int32
        typealias Spaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
        typealias SpaceType = @convention(c) (Int32, UInt64) -> Int32
        typealias Membership = @convention(c) (Int32, CFArray, CFArray) -> Void
        typealias OrderedIn = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<UInt8>) -> Int32
        typealias AXWindowID = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> Int32
        guard let connection = symbol("SLSMainConnectionID", Connection.self),
              let spaces = symbol("SLSCopySpacesForWindows", Spaces.self),
              let spaceType = symbol("SLSSpaceGetType", SpaceType.self),
              let axHandle = dlopen(nil, RTLD_LAZY),
              let axSymbol = dlsym(axHandle, "_AXUIElementGetWindow") else { return nil }
        let axWindowID = unsafeBitCast(axSymbol, to: AXWindowID.self)
        let cid = connection()
        guard cid != 0 else { return nil }
        let add = symbol("SLSAddWindowsToSpaces", Membership.self)
        let remove = symbol("SLSRemoveWindowsFromSpaces", Membership.self)
        let orderedIn = symbol("SLSWindowIsOrderedIn", OrderedIn.self)
        func membership(_ id: CGWindowID) -> [NSNumber]? {
            spaces(cid, 7, [NSNumber(value: id)] as CFArray)?.takeRetainedValue() as? [NSNumber]
        }
        let assign: ((CGWindowID, UInt64) -> Bool)?
        if let add, let remove, orderedIn != nil {
            assign = { id, target in
                guard target != 0, spaceType(cid, target) == 0,
                      let current = membership(id) else { return false }
                if current.map(\.uint64Value) == [target] { return true }
                let windows = [NSNumber(value: id)] as CFArray
                add(cid, windows, [NSNumber(value: target)] as CFArray)
                // Private calls can silently fail. Never remove the old membership
                // unless WindowServer confirms that the destination was added.
                guard membership(id)?.contains(where: { $0.uint64Value == target }) == true else { return false }
                let previous = current.filter { $0.uint64Value != target }
                if !previous.isEmpty { remove(cid, windows, previous as CFArray) }
                return membership(id)?.map(\.uint64Value) == [target]
            }
        } else { assign = nil }
        return Self(desktop: { windowID in
            guard let result = membership(windowID),
                  result.count == 1, let space = result.first?.uint64Value,
                  space != 0, spaceType(cid, space) == 0 else { return nil }
            // Full-screen and sticky windows cannot form an unambiguous desktop group.
            return space
        }, windowID: { element in
            var id: CGWindowID = 0
            guard axWindowID(element, &id) == 0, id != 0 else { return nil }
            return id
        }, isOrderedIn: { id in
            guard let orderedIn else { return nil }
            var value: UInt8 = 0
            guard orderedIn(cid, id, &value) == 0 else { return nil }
            return value != 0
        }, assignDesktop: assign)
    }
}
