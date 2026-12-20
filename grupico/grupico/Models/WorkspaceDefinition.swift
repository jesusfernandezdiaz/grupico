import Foundation

struct WorkspaceKeyword: Identifiable, Codable, Equatable {
    var id = UUID()
    var text = ""
}

struct WorkspaceDefinition: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var keywords: [WorkspaceKeyword] = []

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Sin nombre" : trimmed
    }

    static func match(_ title: String, workspaces: [Self]) -> Self? {
        workspaces.first { $0.matches(title) }
    }

    func matches(_ title: String) -> Bool {
        keywords.contains { keyword in
            let text = keyword.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return !text.isEmpty && title.localizedCaseInsensitiveContains(text)
        }
    }
}
