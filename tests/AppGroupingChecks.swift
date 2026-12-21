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
        // Exclusion is shared by automatic rules and the menu's process grouping.
        let simulator = "/Applications/Xcode.app/Contents/Applications/DeviceHub.app"
        let excluded = ["com.apple.iphonesimulator": simulator]
        precondition(GroupingKey.resolve(pid: 7, bundleID: "com.apple.iphonesimulator", rules: [], excluded: excluded) == nil)
        precondition(GroupingKey.resolve(pid: 7, bundleID: "com.apple.dt.Devices", rules: [], excluded: excluded) == nil)
        precondition(GroupingKey.resolve(pid: 7, bundleID: "com.apple.iphonesimulator", rules: [],
                                         excluded: ["com.apple.dt.Devices": simulator]) == nil)
        precondition(GroupingKey.resolve(pid: 7, bundleID: "com.apple.dt.Devices", rules: rules,
                                         excluded: excluded, bundlePath: simulator) == nil)
        precondition(GroupingKey.resolve(pid: 7, bundleID: nil, rules: [], excluded: excluded,
                                         bundlePath: simulator + "/Contents/Helpers/Simulator.app") == nil)
        precondition(GroupingKey.resolve(pid: 7, bundleID: "other", rules: [], excluded: excluded,
                                         bundlePath: simulator + "Other.app") == .process(7))
        let windows: [(id: Int, pid: pid_t, bundle: String, desktop: UInt64)] = [
            (1, 1, "A", 10), (2, 1, "A", 10), (3, 1, "A", 20), (4, 1, "A", 20),
            (5, 2, "B", 10), (6, 7, "com.apple.dt.Devices", 20)
        ]
        func batches(rules: [AppGroupingRule]) -> [[Int]] {
            DesktopGroupingKey.partition(windows) { window in
                guard let app = GroupingKey.resolve(pid: window.pid, bundleID: window.bundle,
                                                    rules: rules, excluded: excluded) else { return nil }
                return DesktopGroupingKey(app: app, desktop: window.desktop)
            }.map { $0.members.map(\.id) }
        }
        // Same-process windows remain independent across desktops; a grouping
        // rule combines apps only within a desktop, and excluded apps never enter.
        precondition(batches(rules: []) == [[1, 2], [3, 4], [5]])
        precondition(batches(rules: rules) == [[1, 2, 5], [3, 4]])
        print("App grouping checks passed: rules, exclusions by ID/path, helper apps and independent desktop buckets.")
    }
}
