import AppKit

struct WorkspaceSelection: Equatable {
    let groupID: UUID
    let windowID: CGWindowID

    @MainActor static func matches(_ workspace: WorkspaceDefinition, in groups: [Ventanica]) -> [Self] {
        groups.compactMap { group in
            guard let window = group.windows.first(where: { workspace.matches($0.tabName) }) else { return nil }
            return Self(groupID: group.id, windowID: window.id)
        }
    }
}

/// A workspace choice survives the focus macOS restores when entering a desktop.
/// Real input on that desktop releases it so normal window selection still wins.
struct WorkspaceFocusSelection {
    private var preferredWindowID: CGWindowID?

    mutating func request(_ id: CGWindowID) { preferredWindowID = id }
    mutating func release() { preferredWindowID = nil }

    mutating func windowToRestore(selected: CGWindowID, focused: CGWindowID?,
                                  onActiveDesktop: Bool) -> CGWindowID? {
        guard let preferredWindowID else { return nil }
        guard preferredWindowID == selected else { release(); return nil }
        guard onActiveDesktop, let focused, focused != preferredWindowID else { return nil }
        return preferredWindowID
    }
}
