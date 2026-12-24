import AppKit
import ApplicationServices
import Observation

struct ManagedWindow: Identifiable {
    let id: CGWindowID
    let element: AXUIElement
    let pid: pid_t
    let appName: String
    var title: String
    let originalFrame: CGRect
    let originallyMinimized: Bool
    var automaticRule: TabRenameRule.Match? = nil
    var effectiveTabColor: NSColor? { tabColor ?? automaticRule?.color?.nsColor }
    var customName: String? = nil
    var tabColor: NSColor? = nil
    var dockBadge: String? = nil

    var icon: NSImage? { NSRunningApplication(processIdentifier: pid)?.icon }
    var tabName: String { customName ?? automaticRule?.name ?? defaultTabName }
    var defaultTabName: String {
        let windowTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return windowTitle.isEmpty ? appName : windowTitle
    }
    var label: String { defaultTabName }

    func isSame(as other: ManagedWindow) -> Bool { CFEqual(element, other.element) }
}

@Observable @MainActor
final class Ventanica: Identifiable {
    let id = UUID()
    var windows: [ManagedWindow]
    var selectedID: CGWindowID
    var name: String
    var tintColor: NSColor?

    init(windows: [ManagedWindow], name: String) {
        self.windows = windows
        self.selectedID = windows[0].id
        self.name = name
    }

    var selected: ManagedWindow? { windows.first { $0.id == selectedID } }
}
