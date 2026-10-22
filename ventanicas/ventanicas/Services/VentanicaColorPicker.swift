import AppKit

@MainActor
final class VentanicaColorPicker: NSObject {
    // macOS has one shared color panel. Its edits belong only to the group
    // which most recently opened it, even when several groups are visible.
    private weak var group: Ventanica?

    func show(for group: Ventanica) {
        self.group = group
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.title = "Color de \(group.name)"
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.color = group.tintColor ?? .controlAccentColor
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func reset(for group: Ventanica) {
        group.tintColor = nil
        guard self.group?.id == group.id else { return }
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.color = .controlAccentColor
        panel.setTarget(self)
    }

    func dismiss(for group: Ventanica) {
        guard self.group?.id == group.id else { return }
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.orderOut(nil)
        self.group = nil
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        group?.tintColor = sender.color.withAlphaComponent(1)
    }
}
