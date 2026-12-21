import AppKit

@MainActor
final class TabRulesSettingsController: SettingsPaneController {
    private lazy var rules = SettingsTable(columns: [("keyword", "Palabra clave", 230), ("name", "Nombre de la pestaña", 255), ("color", "Color", 125)],
        noun: "regla", empty: "Pulsa + para añadir una regla.",
        add: { [weak self] in self?.addRule() }, remove: { [weak self] in self?.removeRules() })

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 720, height: 415))
        let stack = SettingsUI.stack([
            SettingsUI.label("Cuando el título de una ventana contenga la palabra clave, cambia el nombre de la pestaña, su color o ambos."),
            rules,
            SettingsUI.label("Se aplica la primera regla que coincida, sin distinguir mayúsculas y minúsculas. Los nombres y colores manuales tienen prioridad.", secondary: true)
        ])
        SettingsUI.install(stack, in: view)
        SettingsUI.fillWidth(stack.arrangedSubviews, in: stack)
        rules.heightAnchor.constraint(equalToConstant: 265).isActive = true
    }

    override func refresh() {
        let snapshot = store.renameRules
        rules.reload(ids: snapshot.map { AnyHashable($0.id) }) { [weak self] existing, row, column in
            let rule = snapshot[row]
            if column == "color" {
                let cell = existing as? RuleColorCell ?? RuleColorCell()
                cell.update(rule, choose: { [weak self] in
                    guard let self, let current = self.store.renameRules.first(where: { $0.id == rule.id }) else { return }
                    self.rules.select([AnyHashable(rule.id)])
                    self.store.chooseRuleColor(current)
                }, clear: { [weak self] in
                    guard let self, let index = self.store.renameRules.firstIndex(where: { $0.id == rule.id }) else { return }
                    self.store.dismissRuleColor(rule.id)
                    self.store.renameRules[index].color = nil
                })
                return cell
            }
            return SettingsUI.textCell(existing, value: column == "keyword" ? rule.keyword : rule.replacement,
                placeholder: column == "keyword" ? "Ej. github.com" : "Sin cambios",
                label: column == "keyword" ? "Palabra clave" : "Nombre de la pestaña") { [weak self] text in
                guard let self, let index = self.store.renameRules.firstIndex(where: { $0.id == rule.id }) else { return }
                if column == "keyword" { self.store.renameRules[index].keyword = text }
                else { self.store.renameRules[index].replacement = text }
            }
        }
    }

    private func addRule() {
        view.window?.makeFirstResponder(nil)
        let rule = TabRenameRule()
        store.renameRules.append(rule)
        refresh()
        rules.select([AnyHashable(rule.id)])
        rules.edit(row: store.renameRules.count - 1)
    }

    private func removeRules() {
        view.window?.makeFirstResponder(nil)
        let selected = Set(rules.selectedIDs.compactMap { $0.base as? UUID })
        for id in selected { store.dismissRuleColor(id) }
        store.renameRules.removeAll { selected.contains($0.id) }
        refresh()
    }
}

@MainActor
private final class RuleColorCell: NSStackView {
    private let choose = SettingsButton("Elegir…", action: {})
    private let clear = SettingsButton("", action: {})

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = 4
        choose.controlSize = .small
        choose.setAccessibilityLabel("Elegir color de la pestaña")
        clear.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Quitar color")
        clear.imagePosition = .imageOnly
        clear.isBordered = false
        clear.toolTip = "Quitar color de la regla"
        clear.setAccessibilityLabel("Quitar color")
        addArrangedSubview(choose)
        addArrangedSubview(clear)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(_ rule: TabRenameRule, choose onChoose: @escaping () -> Void, clear onClear: @escaping () -> Void) {
        choose.onAction = onChoose
        clear.onAction = onClear
        if let color = rule.color?.nsColor {
            choose.title = ""
            choose.image = NSImage(size: NSSize(width: 42, height: 14), flipped: false) { rect in
                color.setFill()
                NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3).fill()
                return true
            }
            choose.imagePosition = .imageOnly
        } else {
            choose.title = "Elegir…"
            choose.image = nil
        }
        clear.isHidden = rule.color == nil
    }
}

@MainActor
final class GroupingSettingsController: SettingsPaneController {
    private var selectedID: UUID?
    private var selectedIndex: Int? { store.appRules.firstIndex { $0.id == selectedID } }
    private lazy var automatic: SettingsButton = SettingsButton("Agrupar ventanas automáticamente", kind: .switch) { [weak self] in
        guard let self else { return }
        self.view.window?.makeFirstResponder(nil)
        self.store.autoGroupWindows = self.automatic.state == .on
        self.refresh()
    }
    private lazy var groups = SettingsTable(columns: [("group", "Grupos", 190)], noun: "grupo",
        empty: "Pulsa + para crear un grupo", multiple: false,
        add: { [weak self] in self?.addGroup() }, remove: { [weak self] in self?.removeGroup() })
    private lazy var apps = SettingsAppList(read: { [weak self] in
        guard let self, let index = self.selectedIndex else { return [:] }
        return self.store.appRules[index].apps
    }, write: { [weak self] entries in
        guard let self, self.store.autoGroupWindows, let index = self.selectedIndex else { return }
        self.store.appRules[index].apps = entries
    })

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 720, height: 415))
        groups.onSelection = { [weak self] in
            guard let self else { return }
            self.selectedID = self.groups.selectedIDs.first?.base as? UUID
            self.refresh()
        }
        apps.unavailable = { [weak self] in
            guard let self else { return [] }
            return Set(self.store.appRules.filter { $0.id != self.selectedID }.flatMap { $0.apps.keys })
        }
        apps.excluded = { [weak self] in Set(self?.store.excludedApps.keys.map { $0 } ?? []) }
        let left = SettingsUI.stack([SettingsUI.heading("Grupos"), groups], spacing: 6)
        let right = SettingsUI.stack([SettingsUI.heading("Apps del grupo"), apps], spacing: 6)
        SettingsUI.fillWidth([groups], in: left)
        SettingsUI.fillWidth([apps], in: right)
        left.translatesAutoresizingMaskIntoConstraints = false
        left.widthAnchor.constraint(equalToConstant: 200).isActive = true
        let editor = SettingsUI.stack([left, right], vertical: false, spacing: 16)
        editor.distribution = .fill
        right.setContentHuggingPriority(.defaultLow, for: .horizontal)
        groups.heightAnchor.constraint(equalToConstant: 220).isActive = true
        apps.bottomAnchor.constraint(equalTo: groups.bottomAnchor).isActive = true
        let stack = SettingsUI.stack([automatic,
            SettingsUI.label("Las apps de un mismo grupo compartirán pestañas. Las demás se agruparán por separado."), editor,
            SettingsUI.label("Cada app puede estar en un solo grupo. Las apps excluidas se ignoran.", secondary: true)])
        SettingsUI.install(stack, in: view)
        SettingsUI.fillWidth([stack.arrangedSubviews[1], editor, stack.arrangedSubviews[3]], in: stack)
    }

    override func refresh() {
        let snapshot = store.appRules
        let enabled = store.autoGroupWindows
        automatic.state = enabled ? .on : .off
        if !snapshot.contains(where: { $0.id == selectedID }) { selectedID = snapshot.first?.id }
        groups.reload(ids: snapshot.map { AnyHashable($0.id) }) { [weak self] existing, row, _ in
            let group = snapshot[row]
            let cell = SettingsUI.textCell(existing, value: group.name, placeholder: "Sin nombre",
                                          label: "Nombre del grupo") { [weak self] text in
                guard let self, self.store.autoGroupWindows,
                      let index = self.store.appRules.firstIndex(where: { $0.id == group.id }) else { return }
                self.store.appRules[index].name = text
            }
            (cell as? NSTableCellView)?.textField?.isEnabled = enabled
            return cell
        }
        // Avoid selection callbacks while reflecting a model change.
        if groups.selectedIDs.first?.base as? UUID != selectedID { groups.select(selectedID.map { [AnyHashable($0)] } ?? []) }
        groups.isEnabled = enabled
        apps.isEnabled = enabled && selectedIndex != nil
        apps.list.emptyLabel.stringValue = selectedIndex == nil ? "Selecciona o crea un grupo para añadir apps." : "Arrastra apps aquí o pulsa + para añadirlas."
        apps.refresh()
    }

    private func addGroup() {
        guard store.autoGroupWindows else { return }
        view.window?.makeFirstResponder(nil)
        var number = store.appRules.count + 1
        while store.appRules.contains(where: { $0.name == "Grupo \(number)" }) { number += 1 }
        let group = AppGroupingRule(name: "Grupo \(number)")
        store.appRules.append(group)
        selectedID = group.id
        refresh()
        groups.edit(row: store.appRules.count - 1)
    }

    private func removeGroup() {
        guard store.autoGroupWindows, let index = selectedIndex else { return }
        view.window?.makeFirstResponder(nil)
        store.appRules.remove(at: index)
        selectedID = store.appRules.first?.id
        refresh()
    }
}
