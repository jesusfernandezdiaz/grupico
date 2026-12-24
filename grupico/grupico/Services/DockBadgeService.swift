import AppKit
import ApplicationServices

/// AXStatusLabel is Dock implementation behavior, not a documented notification API.
/// Share one read across all groups, using the store's existing health-check timer.
@MainActor
final class DockBadgeService {
    private let queue = DispatchQueue(label: "dev.ventanicas.dock-badges", qos: .utility)
    private var reading = false
    private var revision = 0

    func refresh(windows: [ManagedWindow], completion: @escaping @MainActor ([pid_t: String]) -> Void) {
        guard !reading, !windows.isEmpty else { return }
        let paths = Dictionary(uniqueKeysWithValues: Set(windows.map(\.pid)).compactMap { pid in
            NSRunningApplication(processIdentifier: pid)?.bundleURL.map { (pid, Self.appPath($0)) }
        })
        guard let dockPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
            .first?.processIdentifier, !paths.isEmpty else { completion([:]); return }
        reading = true
        let revision = revision
        queue.async { [weak self] in
            let labels = Self.read(dockPID: dockPID, paths: Set(paths.values))
            let badges = paths.compactMapValues { labels[$0] }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.reading = false
                guard self.revision == revision else { return }
                completion(badges)
            }
        }
    }

    func stop() { revision += 1 }

    nonisolated static func appPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    nonisolated static func badgeLabel(_ value: String?) -> String? {
        guard let label = value?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { return nil }
        return label
    }

    nonisolated private static func read(dockPID: pid_t, paths: Set<String>) -> [String: String] {
        guard AXIsProcessTrusted() else { return [:] }
        let dock = AXUIElementCreateApplication(dockPID)
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(400))
        func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            guard ContinuousClock.now < deadline else { return nil }
            AXUIElementSetMessagingTimeout(element, 0.05)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
            return value
        }
        // Rediscover the Dock and its items on each pass, including after a Dock restart.
        let containers = attribute(dock, kAXChildrenAttribute) as? [AXUIElement] ?? []
        var labels: [String: String] = [:]
        for list in containers.prefix(16) {
            guard attribute(list, kAXRoleAttribute) as? String == kAXListRole else { continue }
            let items = attribute(list, kAXChildrenAttribute) as? [AXUIElement] ?? []
            for item in items.prefix(256) {
                guard attribute(item, kAXSubroleAttribute) as? String == "AXApplicationDockItem",
                      let url = attribute(item, kAXURLAttribute) as? URL, url.isFileURL else { continue }
                let path = appPath(url)
                guard paths.contains(path),
                      let label = badgeLabel(attribute(item, "AXStatusLabel") as? String) else { continue }
                labels[path] = label
            }
        }
        return labels
    }
}
