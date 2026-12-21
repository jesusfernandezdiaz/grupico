import AppKit
import Observation

/// Settings controllers edit WorkspaceStore directly; observation only refreshes controls.
@MainActor
class SettingsPaneController: NSViewController {
    let store: WorkspaceStore

    init(store: WorkspaceStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        observeStore()
    }

    func refresh() { }

    private func observeStore() {
        withObservationTracking {
            refresh()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeStore() }
        }
    }
}

@MainActor
final class SettingsButton: NSButton {
    var onAction: (() -> Void)?

    init(_ title: String, kind: NSButton.ButtonType = .momentaryPushIn, action: @escaping () -> Void) {
        super.init(frame: .zero)
        self.title = title
        setButtonType(kind)
        bezelStyle = .rounded
        target = self
        self.action = #selector(invoke)
        onAction = action
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    @objc private func invoke() { onAction?() }
}

@MainActor
final class SettingsTextField: NSTextField, NSTextFieldDelegate {
    var onChange: ((String) -> Void)?
    var onBeginEditing: (() -> Void)?

    init(placeholder: String, value: String = "", onChange: @escaping (String) -> Void) {
        super.init(frame: .zero)
        placeholderString = placeholder
        stringValue = value
        isEditable = true
        isSelectable = true
        bezelStyle = .roundedBezel
        delegate = self
        self.onChange = onChange
        setAccessibilityLabel(placeholder)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func controlTextDidBeginEditing(_ obj: Notification) { onBeginEditing?() }

    func controlTextDidChange(_ obj: Notification) { onChange?(stringValue) }

    func update(_ value: String) {
        // Never replace the shared field editor or its selection during live observation.
        if currentEditor() == nil, stringValue != value { stringValue = value }
    }
}

/// Keep the field at its natural height so display and editing share the same baseline.
@MainActor
private final class SettingsTextCell: NSTableCellView {
    init(field: NSTextField) {
        super.init(frame: .zero)
        textField = field
        field.translatesAutoresizingMaskIntoConstraints = false
        field.setContentHuggingPriority(.required, for: .vertical)
        field.setContentCompressionResistancePriority(.required, for: .vertical)
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            field.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

@MainActor
enum SettingsUI {
    static func label(_ text: String, secondary: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.textColor = secondary ? .secondaryLabelColor : .labelColor
        field.font = .systemFont(ofSize: secondary ? NSFont.smallSystemFontSize : NSFont.systemFontSize)
        field.setContentCompressionResistancePriority(.required, for: .vertical)
        return field
    }

    static func heading(_ text: String) -> NSTextField {
        let field = label(text)
        field.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        return field
    }

    static func stack(_ views: [NSView], vertical: Bool = true, spacing: CGFloat = 10) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = vertical ? .vertical : .horizontal
        stack.alignment = vertical ? .leading : .top
        stack.spacing = spacing
        return stack
    }

    static func install(_ content: NSView, in view: NSView, inset: CGFloat = 20) {
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: inset),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -inset),
            content.topAnchor.constraint(equalTo: view.topAnchor, constant: inset),
            content.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -inset)
        ])
    }

    static func fillWidth(_ views: [NSView], in stack: NSStackView) {
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    static func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    static func formRow(_ title: String, controls: [NSView]) -> NSView {
        let label = label(title)
        label.alignment = .right
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let content = stack(controls, spacing: 8)
        let row = stack([label, content], vertical: false, spacing: 12)
        content.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return row
    }

    static func textCell(_ existing: NSView?, value: String, placeholder: String, label: String = "Palabra clave",
                         onChange: @escaping (String) -> Void) -> NSView {
        let field = (existing as? SettingsTextCell)?.textField as? SettingsTextField
            ?? SettingsTextField(placeholder: placeholder, onChange: onChange)
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.onChange = onChange
        field.setAccessibilityLabel(label)
        field.update(value)
        return existing as? SettingsTextCell ?? SettingsTextCell(field: field)
    }

    static func labelCell(_ existing: NSView?, text: String) -> NSView {
        let field = (existing as? SettingsTextCell)?.textField ?? NSTextField(labelWithString: text)
        field.stringValue = text
        field.lineBreakMode = .byTruncatingTail
        return existing as? SettingsTextCell ?? SettingsTextCell(field: field)
    }
}

/// One native table, its scroll view and standard add/remove bar. Selection survives model refreshes.
@MainActor
final class SettingsTable: NSView, NSTableViewDataSource, NSTableViewDelegate {
    let table = NSTableView()
    let scroll = NSScrollView()
    let addButton: SettingsButton
    let removeButton: SettingsButton
    let emptyLabel: NSTextField
    var onSelection: (() -> Void)?
    var onDrop: (([URL]) -> Bool)? {
        didSet { if onDrop != nil { table.registerForDraggedTypes([.fileURL]) } }
    }
    var isEnabled = true {
        didSet {
            table.isEnabled = isEnabled
            addButton.isEnabled = isEnabled
            updateRemoval()
        }
    }
    private var rowIDs: [AnyHashable] = []
    private var cell: ((NSView?, Int, String) -> NSView)?
    private var updating = false
    var selectedIDs: [AnyHashable] { table.selectedRowIndexes.compactMap { rowIDs.indices.contains($0) ? rowIDs[$0] : nil } }

    init(columns: [(String, String, CGFloat)], noun: String, empty: String, multiple: Bool = true,
         add: @escaping () -> Void, remove: @escaping () -> Void) {
        addButton = SettingsButton("", action: add)
        removeButton = SettingsButton("", action: remove)
        emptyLabel = SettingsUI.label(empty, secondary: true)
        super.init(frame: .zero)
        for (id, title, width) in columns {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = title
            column.width = width
            column.minWidth = min(width, 70)
            table.addTableColumn(column)
        }
        if columns.count == 1 { table.headerView = nil }
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = multiple
        table.allowsEmptySelection = true
        table.rowHeight = 28
        table.style = .fullWidth
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel(noun)
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        for (button, symbol, label) in [(addButton, "plus", "Añadir " + noun), (removeButton, "minus", "Quitar " + noun)] {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            button.imagePosition = .imageOnly
            button.bezelStyle = .smallSquare
            button.toolTip = label
            button.setAccessibilityLabel(label)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 28).isActive = true
            button.heightAnchor.constraint(equalToConstant: 24).isActive = true
        }
        let bar = SettingsUI.stack([addButton, removeButton], vertical: false, spacing: 0)
        let stack = SettingsUI.stack([scroll, bar], spacing: 0)
        SettingsUI.install(stack, in: self, inset: 0)
        SettingsUI.fillWidth([scroll, bar], in: stack)
        stack.bottomAnchor.constraint(equalTo: bottomAnchor).isActive = true
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 90).isActive = true
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            emptyLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16)
        ])
        updateRemoval()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func reload(ids: [AnyHashable], cell: @escaping (NSView?, Int, String) -> NSView) {
        self.cell = cell
        if rowIDs != ids {
            let selected = Set(selectedIDs)
            updating = true
            rowIDs = ids
            table.reloadData()
            table.selectRowIndexes(IndexSet(ids.indices.filter { selected.contains(ids[$0]) }), byExtendingSelection: false)
            updating = false
        } else {
            // Reconfigure visible cells in place so typing and color-panel updates keep focus.
            for row in ids.indices {
                for (column, item) in table.tableColumns.enumerated() {
                    if let existing = table.view(atColumn: column, row: row, makeIfNecessary: false) {
                        _ = cell(existing, row, item.identifier.rawValue)
                    }
                }
            }
        }
        emptyLabel.isHidden = !ids.isEmpty
        updateRemoval()
    }

    func select(_ ids: [AnyHashable]) {
        table.selectRowIndexes(IndexSet(rowIDs.indices.filter { ids.contains(rowIDs[$0]) }), byExtendingSelection: false)
        updateRemoval()
    }

    func edit(row: Int, column: Int = 0) {
        guard rowIDs.indices.contains(row) else { return }
        table.scrollRowToVisible(row)
        if let cell = table.view(atColumn: column, row: row, makeIfNecessary: true) as? NSTableCellView,
           let field = cell.textField {
            window?.makeFirstResponder(field)
            field.selectText(nil)
        }
    }

    private func updateRemoval() { removeButton.isEnabled = isEnabled && !table.selectedRowIndexes.isEmpty }
    func numberOfRows(in tableView: NSTableView) -> Int { rowIDs.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn else { return nil }
        let view = cell?(nil, row, tableColumn.identifier.rawValue)
        if let field = (view as? NSTableCellView)?.textField as? SettingsTextField, rowIDs.indices.contains(row) {
            let id = rowIDs[row]
            field.onBeginEditing = { [weak self] in self?.select([id]) }
        }
        return view
    }
    func tableViewSelectionDidChange(_ notification: Notification) {
        updateRemoval()
        if !updating { onSelection?() }
    }
    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo,
                   proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard isEnabled, onDrop != nil,
              info.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) else { return [] }
        tableView.setDropRow(-1, dropOperation: .on)
        return .copy
    }
    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo,
                   row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard isEnabled, let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                        options: [.urlReadingFileURLsOnly: true]) as? [URL] else { return false }
        return onDrop?(urls) ?? false
    }
}
