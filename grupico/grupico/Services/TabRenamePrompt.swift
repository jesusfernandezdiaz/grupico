import AppKit

@MainActor
enum TabRenamePrompt {
    static func name(for member: ManagedWindow) -> String? {
        // The group frame deliberately cannot become key. Edit in a separate
        // native dialog so the field can receive keyboard focus without raising it.
        let alert = NSAlert()
        alert.messageText = "Renombrar pestaña"
        alert.informativeText = "Elige un nombre para esta pestaña. Deja el campo vacío para usar el título de la ventana."
        alert.addButton(withTitle: "Guardar")
        alert.addButton(withTitle: "Cancelar")
        alert.buttons[1].keyEquivalent = "\u{1b}"

        let field = NSTextField(string: member.tabName)
        field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        field.placeholderString = member.defaultTabName
        field.setAccessibilityLabel("Nombre de la pestaña")
        alert.accessoryView = field
        alert.layout()
        alert.window.initialFirstResponder = field
        alert.window.makeFirstResponder(field)
        field.selectText(nil)

        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }
}
