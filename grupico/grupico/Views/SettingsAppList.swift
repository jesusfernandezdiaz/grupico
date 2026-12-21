import AppKit
import UniformTypeIdentifiers

@MainActor
final class SettingsAppList: NSView {
    var readEntries: () -> [String: String]
    var writeEntries: ([String: String]) -> Void
    var unavailable: () -> Set<String> = { [] }
    var excluded: () -> Set<String> = { [] }
    var isEnabled = true { didSet { list.isEnabled = isEnabled } }
    private(set) lazy var list = SettingsTable(columns: [("app", "App", 300)], noun: "apps",
        empty: "Arrastra apps aquí o pulsa + para añadirlas.",
        add: { [weak self] in self?.showMenu() }, remove: { [weak self] in self?.removeSelected() })

    init(read: @escaping () -> [String: String], write: @escaping ([String: String]) -> Void) {
        readEntries = read
        writeEntries = write
        super.init(frame: .zero)
        SettingsUI.install(list, in: self, inset: 0)
        list.bottomAnchor.constraint(equalTo: bottomAnchor).isActive = true
        list.onDrop = { [weak self] urls in self?.add(urls) ?? false }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func refresh() {
        let apps = readEntries().map { id, path in
            SettingsAppEntry(id: id, url: NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) ?? URL(fileURLWithPath: path))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let excluded = excluded()
        list.reload(ids: apps.map { AnyHashable($0.id) }) { existing, row, _ in
            let app = apps[row]
            let cell = existing as? SettingsAppCell ?? SettingsAppCell()
            cell.update(app, excluded: excluded.contains(app.id))
            return cell
        }
    }

    @discardableResult
    func add(_ urls: [URL]) -> Bool {
        guard isEnabled else { return false }
        var entries = readEntries()
        let unavailable = unavailable()
        var added: [AnyHashable] = []
        var conflict = false
        for url in urls {
            guard url.isFileURL, url.pathExtension.lowercased() == "app",
                  let bundle = Bundle(url: url), bundle.executableURL != nil,
                  let id = bundle.bundleIdentifier, id != Bundle.main.bundleIdentifier,
                  entries[id] == nil else { continue }
            if unavailable.contains(id) { conflict = true; continue }
            entries[id] = url.path
            added.append(AnyHashable(id))
        }
        if !added.isEmpty {
            writeEntries(entries)
            refresh()
            list.select(added)
        }
        if conflict {
            let alert = NSAlert()
            alert.messageText = "Alguna app ya pertenece a otro grupo"
            alert.informativeText = "Quítala de su grupo actual antes de añadirla aquí."
            if let window { alert.beginSheetModal(for: window) }
        }
        return !added.isEmpty
    }

    private func removeSelected() {
        guard isEnabled else { return }
        let selected = Set(list.selectedIDs.compactMap { $0.base as? String })
        writeEntries(readEntries().filter { !selected.contains($0.key) })
        refresh()
    }

    private func showMenu() {
        guard isEnabled else { return }
        let menu = NSMenu()
        var seen = unavailable().union(readEntries().keys)
        let running = NSWorkspace.shared.runningApplications.compactMap { app -> SettingsAppEntry? in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier,
                  id != Bundle.main.bundleIdentifier, let url = app.bundleURL,
                  seen.insert(id).inserted else { return nil }
            return SettingsAppEntry(id: id, url: url)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for app in running {
            let item = NSMenuItem(title: app.name, action: #selector(chooseApp(_:)), keyEquivalent: "")
            item.target = self
            item.image = app.icon
            item.representedObject = app.url
            menu.addItem(item)
        }
        if !running.isEmpty { menu.addItem(.separator()) }
        let other = NSMenuItem(title: "Otra…", action: #selector(chooseOther), keyEquivalent: "")
        other.target = self
        menu.addItem(other)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: list.addButton.bounds.maxY), in: list.addButton)
    }

    @objc private func chooseApp(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { add([url]) }
    }

    @objc private func chooseOther() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK { self?.add(panel.urls) }
        }
    }
}

private struct SettingsAppEntry {
    let id: String
    let url: URL
    var name: String { FileManager.default.displayName(atPath: url.path) }
    var icon: NSImage {
        let image = NSWorkspace.shared.icon(forFile: url.path)
        image.size = NSSize(width: 18, height: 18)
        return image
    }
}

@MainActor
private final class SettingsAppCell: NSStackView {
    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let badge = SettingsUI.label("Excluida", secondary: true)

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = 8
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([icon.widthAnchor.constraint(equalToConstant: 18), icon.heightAnchor.constraint(equalToConstant: 18)])
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addArrangedSubview(icon)
        addArrangedSubview(name)
        addArrangedSubview(badge)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(_ app: SettingsAppEntry, excluded: Bool) {
        icon.image = app.icon
        name.stringValue = app.name
        badge.isHidden = !excluded
        toolTip = app.url.path
    }
}

@MainActor
final class ExcludedAppsSettingsController: SettingsPaneController {
    private lazy var apps = SettingsAppList(read: { [weak self] in self?.store.excludedApps ?? [:] }, write: { [weak self] in
        self?.store.excludedApps = $0
    })

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 460))
        let stack = SettingsUI.stack([SettingsUI.label("Grupico no juntará automáticamente las ventanas de estas apps."), apps])
        SettingsUI.install(stack, in: view)
        SettingsUI.fillWidth(stack.arrangedSubviews, in: stack)
        apps.heightAnchor.constraint(equalToConstant: 340).isActive = true
    }

    override func refresh() { apps.refresh() }
}
