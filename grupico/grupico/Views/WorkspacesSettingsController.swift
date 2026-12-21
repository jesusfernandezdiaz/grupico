import AppKit

@MainActor
final class WorkspacesSettingsController: SettingsPaneController {
    private var selectedID: UUID?
    private var selectedIndex: Int? { store.workspaces.firstIndex { $0.id == selectedID } }
    private lazy var spaces = SettingsTable(columns: [("workspace", "Espacios de trabajo", 215)], noun: "espacio de trabajo",
        empty: "Pulsa + para crear un espacio", multiple: false,
        add: { [weak self] in self?.addWorkspace() }, remove: { [weak self] in self?.removeWorkspace() })
    private lazy var keywords = SettingsTable(columns: [("keyword", "Palabras clave", 360)], noun: "palabra clave",
        empty: "Pulsa + para añadir palabras clave.",
        add: { [weak self] in self?.addKeyword() }, remove: { [weak self] in self?.removeKeywords() })
    private lazy var up = SettingsButton("", action: { [weak self] in self?.moveWorkspace(by: -1) })
    private lazy var down = SettingsButton("", action: { [weak self] in self?.moveWorkspace(by: 1) })

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 460))
        spaces.onSelection = { [weak self] in
            guard let self else { return }
            self.selectedID = self.spaces.selectedIDs.first?.base as? UUID
            self.refresh()
        }
        for (button, symbol, title) in [(up, "chevron.up", "Subir espacio de trabajo"), (down, "chevron.down", "Bajar espacio de trabajo")] {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            button.imagePosition = .imageOnly
            button.bezelStyle = .smallSquare
            button.toolTip = title
            button.setAccessibilityLabel(title)
        }
        let order = SettingsUI.stack([up, down], vertical: false, spacing: 4)
        let left = SettingsUI.stack([SettingsUI.heading("Espacios de trabajo"), spaces, order,
                                    SettingsUI.label("Si coinciden varios espacios, se usa el primero.", secondary: true)], spacing: 6)
        SettingsUI.fillWidth([spaces, left.arrangedSubviews[3]], in: left)
        left.translatesAutoresizingMaskIntoConstraints = false
        left.widthAnchor.constraint(equalToConstant: 225).isActive = true
        spaces.heightAnchor.constraint(equalToConstant: 250).isActive = true
        let right = SettingsUI.stack([SettingsUI.heading("Pestañas del espacio"), SettingsUI.label("Palabras clave"), keywords], spacing: 6)
        SettingsUI.fillWidth([keywords], in: right)
        right.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let editor = SettingsUI.stack([left, right], vertical: false, spacing: 16)
        editor.distribution = .fill
        keywords.bottomAnchor.constraint(equalTo: spaces.bottomAnchor).isActive = true
        let stack = SettingsUI.stack([
            SettingsUI.label("Al poner al frente una pestaña de un espacio de trabajo, los demás grupos muestran su primera pestaña de ese espacio."),
            editor,
            SettingsUI.label("Se busca en el título visible, sin distinguir mayúsculas. Basta una palabra clave; los grupos sin coincidencias conservan su pestaña.", secondary: true)
        ], spacing: 12)
        SettingsUI.install(stack, in: view)
        SettingsUI.fillWidth(stack.arrangedSubviews, in: stack)
    }

    override func refresh() {
        let snapshot = store.workspaces
        if !snapshot.contains(where: { $0.id == selectedID }) { selectedID = snapshot.first?.id }
        spaces.reload(ids: snapshot.map { AnyHashable($0.id) }) { [weak self] existing, row, _ in
            let workspace = snapshot[row]
            return SettingsUI.textCell(existing, value: workspace.name, placeholder: "Sin nombre",
                                       label: "Nombre del espacio de trabajo") { [weak self] text in
                guard let self, let index = self.store.workspaces.firstIndex(where: { $0.id == workspace.id }) else { return }
                self.store.workspaces[index].name = text
            }
        }
        if spaces.selectedIDs.first?.base as? UUID != selectedID { spaces.select(selectedID.map { [AnyHashable($0)] } ?? []) }
        let index = selectedIndex
        up.isEnabled = index.map { $0 > 0 } ?? false
        down.isEnabled = index.map { $0 < snapshot.count - 1 } ?? false
        keywords.isEnabled = index != nil
        keywords.emptyLabel.stringValue = index == nil ? "Selecciona o crea un espacio para añadir palabras clave." : "Pulsa + para añadir palabras clave."
        let workspace = index.map { snapshot[$0] }
        let words = workspace?.keywords ?? []
        keywords.reload(ids: words.map { AnyHashable($0.id) }) { [weak self] existing, row, _ in
            let word = words[row]
            return SettingsUI.textCell(existing, value: word.text, placeholder: "Ej. inspi") { [weak self] text in
                guard let self, let index = self.store.workspaces.firstIndex(where: { $0.id == workspace?.id }),
                      let keywordIndex = self.store.workspaces[index].keywords.firstIndex(where: { $0.id == word.id }) else { return }
                self.store.workspaces[index].keywords[keywordIndex].text = text
            }
        }
    }

    private func addWorkspace() {
        view.window?.makeFirstResponder(nil)
        var number = store.workspaces.count + 1
        while store.workspaces.contains(where: { $0.name == "Espacio \(number)" }) { number += 1 }
        let workspace = WorkspaceDefinition(name: "Espacio \(number)")
        store.workspaces.append(workspace)
        selectedID = workspace.id
        refresh()
        spaces.edit(row: store.workspaces.count - 1)
    }

    private func removeWorkspace() {
        guard let index = selectedIndex else { return }
        view.window?.makeFirstResponder(nil)
        store.workspaces.remove(at: index)
        selectedID = store.workspaces.isEmpty ? nil : store.workspaces[min(index, store.workspaces.count - 1)].id
        refresh()
    }

    private func moveWorkspace(by offset: Int) {
        guard let index = selectedIndex, store.workspaces.indices.contains(index + offset) else { return }
        view.window?.makeFirstResponder(nil)
        store.workspaces.swapAt(index, index + offset)
        refresh()
    }

    private func addKeyword() {
        guard let index = selectedIndex else { return }
        view.window?.makeFirstResponder(nil)
        let keyword = WorkspaceKeyword()
        store.workspaces[index].keywords.append(keyword)
        refresh()
        keywords.select([AnyHashable(keyword.id)])
        keywords.edit(row: store.workspaces[index].keywords.count - 1)
    }

    private func removeKeywords() {
        guard let index = selectedIndex else { return }
        view.window?.makeFirstResponder(nil)
        let selected = Set(keywords.selectedIDs.compactMap { $0.base as? UUID })
        store.workspaces[index].keywords.removeAll { selected.contains($0.id) }
        refresh()
    }
}
