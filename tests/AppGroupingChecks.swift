import Foundation

@main
struct AppGroupingChecks {
    static func main() throws {
        let work = AppGroupingRule(name: "Trabajo", apps: ["A": "/A.app", "B": "/B.app"])
        let other = AppGroupingRule(name: "Trabajo", apps: ["C": "/C.app"])
        let data = try JSONEncoder().encode([work, other])
        let rules = try JSONDecoder().decode([AppGroupingRule].self, from: data)
        func key(_ pid: pid_t, _ id: String?) -> GroupingKey? {
            GroupingKey.resolve(pid: pid, bundleID: id, rules: rules, excluded: [:])
        }
        precondition(key(1, "A") == .rule(work.id))
        precondition(key(1, "A") == key(2, "B"))
        precondition(key(2, "B") != key(3, "C"))
        precondition(key(4, "D") == .process(4))
        precondition(key(5, nil) == .process(5))
        precondition(GroupingKey.resolve(pid: 2, bundleID: "B", rules: rules, excluded: work.apps) == nil)
        print("App grouping checks passed.")
    }
}
