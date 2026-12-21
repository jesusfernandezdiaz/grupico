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
                        excluded: [String: String], bundlePath: String? = nil) -> Self? {
        guard !isExcluded(bundleID: bundleID, bundlePath: bundlePath, excluded: excluded) else { return nil }
        guard let bundleID else { return .process(pid) }
        guard let rule = rules.first(where: { $0.apps[bundleID] != nil }) else { return .process(pid) }
        return .rule(rule.id)
    }

    static func isExcluded(bundleID: String?, bundlePath: String?, excluded: [String: String]) -> Bool {
        if let bundleID, excluded[bundleID] != nil { return true }
        // Xcode renamed Simulator to Device Hub. Existing exclusions must
        // survive the app's bundle identifier and installation path changing.
        let simulatorIDs: Set<String> = ["com.apple.iphonesimulator", "com.apple.dt.Devices"]
        if let bundleID, simulatorIDs.contains(bundleID),
           excluded.keys.contains(where: { simulatorIDs.contains($0) }) { return true }
        guard let bundlePath else { return false }
        let path = URL(fileURLWithPath: bundlePath).standardizedFileURL.resolvingSymlinksInPath().path
        return excluded.values.contains { excludedPath in
            guard !excludedPath.isEmpty else { return false }
            let root = URL(fileURLWithPath: excludedPath).standardizedFileURL.resolvingSymlinksInPath().path
            return path == root || path.hasPrefix(root + "/")
        }
    }
}

/// A rule or process can have an independent group on each desktop.
struct DesktopGroupingKey: Hashable {
    let app: GroupingKey
    let desktop: UInt64?

    static func partition<Element>(_ elements: [Element], key: (Element) -> Self?) -> [(key: Self, members: [Element])] {
        var buckets: [Self: [Element]] = [:]
        var order: [Self] = []
        for element in elements {
            guard let group = key(element) else { continue }
            if buckets[group] == nil { order.append(group) }
            buckets[group, default: []].append(element)
        }
        return order.map { ($0, buckets[$0] ?? []) }
    }
}
