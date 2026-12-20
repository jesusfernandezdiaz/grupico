import Foundation

struct WorkspaceKeyword: Identifiable, Codable, Equatable {
    var id = UUID()
    var text = ""
}

struct WorkspaceDefinition: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var keywords: [WorkspaceKeyword] = []

    func matches(_ title: String) -> Bool {
        keywords.contains { keyword in
            let text = keyword.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return !text.isEmpty && title.localizedCaseInsensitiveContains(text)
        }
    }
}
