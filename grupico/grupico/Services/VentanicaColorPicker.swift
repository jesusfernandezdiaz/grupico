import AppKit

@MainActor
final class VentanicaColorPicker: NSObject {
    // macOS has one shared color panel. Its edits belong only to the tab or group
    // which most recently opened it, even when several groups are visible.
    private weak var group: Ventanica?

    private var tabID: CGWindowID?

    func show(for group: Ventanica, tab: ManagedWindow? = nil) {
        tabID = tab?.id
        self.group = group
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.title = tab == nil ? "Color de \(group.name)" : "Color de la pestaña"
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.color = tab?.tabColor ?? group.tintColor ?? .controlAccentColor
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
        panel.color = group.tintColor ?? .controlAccentColor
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
        guard let group else { return }
        let color = sender.color.withAlphaComponent(1)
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
