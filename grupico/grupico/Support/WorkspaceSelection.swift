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
