import AppKit

@MainActor
final class VentanicaColorPicker: NSObject {
    // macOS has one shared color panel. Its edits belong only to the tab or group
    // which most recently opened it, even when several groups are visible.
    private weak var group: Ventanica?

    private var tabID: CGWindowID?
    private var ruleID: UUID?
    private var updateRule: ((NSColor) -> Void)?

    func showRule(_ rule: TabRenameRule, update: @escaping (NSColor) -> Void) {
        group = nil
        tabID = nil
        ruleID = rule.id
        updateRule = update
        present(title: "Color de la regla", color: rule.color?.nsColor ?? .controlAccentColor)
    }

    func dismissRule(_ id: UUID) {
        guard ruleID == id else { return }
        ruleID = nil
        updateRule = nil
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.orderOut(nil)
    }

    func show(for group: Ventanica, tab: ManagedWindow? = nil) {
        tabID = tab?.id
        self.group = group
        ruleID = nil
        updateRule = nil
        present(title: tab == nil ? "Color de \(group.name)" : "Color de la pestaña",
                color: tab?.effectiveTabColor ?? group.tintColor ?? .controlAccentColor)
    }

    private func present(title: String, color: NSColor) {
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.title = title
        panel.showsAlpha = true
        panel.isContinuous = true
        panel.color = color
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func reset(for group: Ventanica, tab: ManagedWindow? = nil) {
        if let tab {
            guard let index = group.windows.firstIndex(where: { $0.id == tab.id }) else { return }
            group.windows[index].tabColor = nil
        } else {
            group.tintColor = nil
        }
        guard self.group === group, tabID == tab?.id else { return }
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.color = tab?.automaticRule?.color?.nsColor ?? group.tintColor ?? .controlAccentColor
        panel.setTarget(self)
    }

    func dismiss(for group: Ventanica) {
        guard self.group?.id == group.id else { return }
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.orderOut(nil)
        self.group = nil
        tabID = nil
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        if let updateRule { updateRule(sender.color); return }
        guard let group else { return }
        let color = sender.color
        if let tabID {
            guard let index = group.windows.firstIndex(where: { $0.id == tabID }) else {
                dismiss(for: group)
                return
            }
            group.windows[index].tabColor = color
        } else {
            group.tintColor = color
        }
    }
}
