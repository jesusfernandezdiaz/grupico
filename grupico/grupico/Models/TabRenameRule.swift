import Foundation

struct TabRenameRule: Identifiable, Codable {
    var id = UUID()
    var keyword = ""
    var replacement = ""

    static func match(_ title: String, rules: [Self]) -> String? {
        for rule in rules {
            let key = rule.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = rule.replacement.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !name.isEmpty else { continue }
            if title.localizedCaseInsensitiveContains(key) { return name }
        }
        return nil
    }
}
