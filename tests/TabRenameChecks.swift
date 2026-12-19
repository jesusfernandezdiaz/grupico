import AppKit

@main
struct TabRenameChecks {
    static func main() throws {
        let rules = [
            TabRenameRule(keyword: " ", replacement: "Vacío"),
            TabRenameRule(keyword: "github", replacement: " "),
            TabRenameRule(keyword: " Grupico ", replacement: " Proyecto "),
            TabRenameRule(keyword: "github", replacement: "Código")
        ]
        let data = try JSONEncoder().encode(rules)
        let saved = try JSONDecoder().decode([TabRenameRule].self, from: data)
        precondition(TabRenameRule.match("Issue · grupico — GitHub", rules: saved)?.name == "Proyecto")
        precondition(TabRenameRule.match("Issue — GitHub", rules: saved)?.name == "Código")
        precondition(TabRenameRule.match("Inicio", rules: saved) == nil)
        precondition(TabRenameRule.match("Grupico", rules: []) == nil)
        let color = RuleColor(NSColor(srgbRed: 0.1, green: 0.4, blue: 0.7, alpha: 0.6))!
        let colored = [
            TabRenameRule(keyword: "github"),
            TabRenameRule(keyword: "github", color: color),
            TabRenameRule(keyword: "git", replacement: "Proyecto", color: color)
        ]
        let encoded = try JSONEncoder().encode(colored)
        let restored = try JSONDecoder().decode([TabRenameRule].self, from: encoded)
        let colorOnly = TabRenameRule.match("GitHub", rules: restored)
        precondition(colorOnly?.name == nil && colorOnly?.color == color)
        let both = TabRenameRule.match("GitLab", rules: restored)
        precondition(both?.name == "Proyecto" && both?.color == color)
        precondition(TabRenameRule.match("Inicio", rules: restored) == nil)
        let legacy = #"{"id":"84D028CA-624E-4F07-955C-DDA947868380","keyword":"web","replacement":"Sitio"}"#
        let oldRule = try JSONDecoder().decode(TabRenameRule.self, from: Data(legacy.utf8))
        precondition(oldRule.color == nil && oldRule.replacement == "Sitio")
        print("Tab rename and color checks passed.")
    }
}
