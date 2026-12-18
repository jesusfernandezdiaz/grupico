import Foundation

struct AppGroupingRule: Identifiable, Codable {
    var id = UUID()
    var name: String
    var apps: [String: String] = [:]
}

enum GroupingKey: Hashable {
    case process(pid_t)
    case rule(UUID)

    static func resolve(pid: pid_t, bundleID: String?, rules: [AppGroupingRule],
                        excluded: [String: String]) -> Self? {
        guard let bundleID else { return .process(pid) }
        guard excluded[bundleID] == nil else { return nil }
        guard let rule = rules.first(where: { $0.apps[bundleID] != nil }) else { return .process(pid) }
        return .rule(rule.id)
    }
}
