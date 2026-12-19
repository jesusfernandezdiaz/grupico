import Foundation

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
        precondition(TabRenameRule.match("Issue · grupico — GitHub", rules: saved) == "Proyecto")
        precondition(TabRenameRule.match("Issue — GitHub", rules: saved) == "Código")
        precondition(TabRenameRule.match("Inicio", rules: saved) == nil)
        precondition(TabRenameRule.match("Grupico", rules: []) == nil)
        print("Tab rename checks passed.")
    }
}
