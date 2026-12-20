import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct GrupicoSettings: View {
    let store: WorkspaceStore

    var body: some View {
        TabView {
            settingsRow("Atajos de teclado:") {
                Toggle("Cambiar de pestaña usando ⌘1, ⌘2, etc", isOn: Bindable(store).tabShortcutsEnabled)
                    .disabled(store.workspacesEnabled)
                if store.workspacesEnabled {
                    Text("Los atajos ⌘1…⌘9 cambian de espacio de trabajo mientras ese modo está activo.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.checkbox)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, 14)
            .padding([.horizontal, .bottom], 20)
            .tabItem { Label("General", systemImage: "gearshape") }
            AppearanceSettingsView()
                .tabItem { Label("Apariencia", systemImage: "paintpalette") }
            RulesSettingsView(store: store)
                .padding(.top, 12)
                .padding([.horizontal, .bottom], 20)
                .tabItem { Label("Reglas", systemImage: "list.bullet.rectangle") }
            WorkspacesSettingsView(store: store)
                .padding(20)
                .tabItem { Label("Espacios de trabajo", systemImage: "square.grid.2x2") }
            VStack(alignment: .leading, spacing: 8) {
                Text("Grupico no juntará automáticamente las ventanas de estas apps.")
                AppList(entries: Bindable(store).excludedApps)
            }
            .padding(20)
                .tabItem { Label("Apps excluidas", systemImage: "minus.circle") }
        }
        .frame(width: 680, height: 430)
    }
}

private struct AppearanceSettingsView: View {
    @AppStorage("showTabIcon") private var showTabIcon = true
    @AppStorage("showTabCloseButton") private var showCloseButton = true
    @AppStorage("tabButtonClosesWindow") private var closesWindow = false

    var body: some View {
        VStack(spacing: 18) {
            settingsRow("Icono de la app:") {
                Toggle("Mostrar icono en la pestaña", isOn: $showTabIcon)
            }
            Divider()
            settingsRow("Cierre de pestañas:") {
                Toggle("Mostrar botón cerrar", isOn: $showCloseButton)
                if showCloseButton {
                    Picker("Acción del botón cerrar", selection: $closesWindow) {
                        Text("El botón cerrar cierra la ventana").tag(true)
                        Text("El botón cerrar saca a la ventana del grupo").tag(false)
                    }
                    .labelsHidden()
                    .pickerStyle(.radioGroup)
                    .padding(.leading, 20)
                }
            }
        }
        .controlSize(.regular)
        .toggleStyle(.checkbox)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, 14)
        .padding([.horizontal, .bottom], 20)
    }
}

@MainActor
private func settingsRow<Content: View>(_ title: LocalizedStringKey,
                                        @ViewBuilder controls: () -> Content) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(title).frame(width: 168, alignment: .trailing)
        VStack(alignment: .leading, spacing: 6, content: controls)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RulesSettingsView: NSViewRepresentable {
    let store: WorkspaceStore

    func makeNSView(context: Context) -> NSTabView {
        let tabs = NSTabView(frame: NSRect(x: 0, y: 0, width: 560, height: 348))
        tabs.tabPosition = .top
        tabs.tabViewBorderType = .bezel
        tabs.font = .systemFont(ofSize: NSFont.systemFontSize(for: .regular))
        tabs.allowsTruncatedLabels = false
        tabs.addTabViewItem(item("Pestañas", content: TabRulesView(store: store)))
        tabs.addTabViewItem(item("Grupos", content: AutomaticGroupingView(store: store)))
        tabs.selectTabViewItem(at: 0)
        return tabs
    }

    private func item<Content: View>(_ label: String, content: Content) -> NSTabViewItem {
        let item = NSTabViewItem(identifier: label)
        item.label = label
        let host = NSHostingView(rootView: content.padding(16))
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        item.view = host
        return item
    }

    func updateNSView(_ tabs: NSTabView, context: Context) {
        // Both hosted views observe the shared store directly. AppKit owns selection.
    }
}

private struct TabRulesView: View {
    @Bindable var store: WorkspaceStore
    @State private var selection = Set<UUID>()
    private enum Field: Hashable {
        case keyword(UUID), replacement(UUID)
    }
    @FocusState private var focusedField: Field?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Cuando el título de una ventana contenga la palabra clave, cambia el nombre de la pestaña, su color o ambos.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("Palabra clave").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Nombre de la pestaña").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Color").frame(width: 92, alignment: .leading)
                }
                .font(.callout.weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, 6)
                Divider()
                ScrollViewReader { proxy in
                    List($store.renameRules, selection: $selection) { $rule in
                        HStack(spacing: 12) {
                            TextField("Ej. github.com", text: $rule.keyword)
                                .accessibilityLabel("Palabra clave")
                                .focused($focusedField, equals: .keyword(rule.id))
                            TextField("Sin cambios", text: $rule.replacement)
                                .accessibilityLabel("Nombre de la pestaña")
                                .focused($focusedField, equals: .replacement(rule.id))
                                HStack(spacing: 6) {
                                    Button {
                                        selection = [rule.id]
                                        store.chooseRuleColor(rule)
                                    } label: {
                                        if let color = rule.color {
                                            RoundedRectangle(cornerRadius: 3)
                                                .fill(Color(nsColor: color.nsColor))
                                                .frame(width: 42, height: 14)
                                        } else {
                                            Text("Elegir…")
                                        }
                                    }
                                    .accessibilityLabel("Elegir color de la pestaña")
                                    if rule.color != nil {
                                        Button {
                                            store.dismissRuleColor(rule.id)
                                            rule.color = nil
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                        }
                                        .buttonStyle(.borderless)
                                        .help("Quitar color de la regla")
                                        .accessibilityLabel("Quitar color")
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .frame(width: 92, alignment: .leading)
                        }
                        .textFieldStyle(.roundedBorder)
                        .padding(.vertical, 3)
                    }
                    .listStyle(.bordered(alternatesRowBackgrounds: true))
                    .overlay {
                        if store.renameRules.isEmpty {
                            Text("Pulsa + para añadir una regla.").foregroundStyle(.secondary)
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: store.renameRules.count) { old, new in
                        guard new > old, let id = store.renameRules.last?.id else { return }
                        proxy.scrollTo(id)
                        focusedField = .keyword(id)
                    }
                }
                ListButtons(noun: "regla", canRemove: !selection.isEmpty) {
                    let rule = TabRenameRule()
                    store.renameRules.append(rule)
                    selection = [rule.id]
                } remove: {
                    focusedField = nil
                    for id in selection { store.dismissRuleColor(id) }
                    store.renameRules.removeAll { selection.contains($0.id) }
                    selection.removeAll()
                }
            }
            .border(Color(nsColor: .separatorColor))
            Text("Se aplica la primera regla que coincida, sin distinguir mayúsculas y minúsculas. Los nombres y colores manuales tienen prioridad.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: focusedField) { _, field in
            switch field {
            case .keyword(let id), .replacement(let id): selection = [id]
            case nil: break
            }
        }
    }
}

private struct AutomaticGroupingView: View {
    @Bindable var store: WorkspaceStore
    @State private var selectedID: UUID?

    private var selectedRule: AppGroupingRule? {
        store.appRules.first { $0.id == selectedID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Agrupar ventanas automáticamente", isOn: $store.autoGroupWindows)
                .toggleStyle(.checkbox)
            Text("Las apps de un mismo grupo compartirán pestañas. Las demás se agruparán por separado.")
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Grupos").fontWeight(.medium)
                    VStack(spacing: 0) {
                        List(store.appRules, selection: $selectedID) { rule in
                            Text(rule.name.isEmpty ? "Sin nombre" : rule.name).lineLimit(1)
                        }
                        .listStyle(.bordered(alternatesRowBackgrounds: true))
                        .overlay {
                            if store.appRules.isEmpty {
                                Text("Pulsa + para crear un grupo").foregroundStyle(.secondary)
                                    .font(.callout).allowsHitTesting(false)
                            }
                        }
                        ListButtons(noun: "grupo", canRemove: selectedRule != nil) {
                            var number = store.appRules.count + 1
                            while store.appRules.contains(where: { $0.name == "Grupo \(number)" }) { number += 1 }
                            let rule = AppGroupingRule(name: "Grupo \(number)")
                            store.appRules.append(rule)
                            selectedID = rule.id
                        } remove: {
                            store.appRules.removeAll { $0.id == selectedID }
                            selectedID = store.appRules.first?.id
                        }
                    }
                    .border(Color(nsColor: .separatorColor))
                }
                .frame(width: 190)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Apps del grupo").fontWeight(.medium)
                    if let rule = selectedRule {
                        TextField("Nombre del grupo", text: binding(rule, \.name))
                        AppList(entries: binding(rule, \.apps),
                                unavailable: Set(store.appRules.filter { $0.id != rule.id }.flatMap { $0.apps.keys }),
                                excluded: Set(store.excludedApps.keys))
                            .id(rule.id)
                    } else {
                        Text("Selecciona o crea un grupo para añadir apps.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .border(Color(nsColor: .separatorColor))
                    }
                }
            }
            .disabled(!store.autoGroupWindows)
            .allowsHitTesting(store.autoGroupWindows)
            .opacity(store.autoGroupWindows ? 1 : 0.5)
            Text("Cada app puede estar en un solo grupo. Las apps excluidas se ignoran.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .onAppear { if selectedRule == nil { selectedID = store.appRules.first?.id } }
    }

    private func binding<Value>(_ rule: AppGroupingRule, _ path: WritableKeyPath<AppGroupingRule, Value>) -> Binding<Value> {
        Binding {
            (store.appRules.first { $0.id == rule.id } ?? rule)[keyPath: path]
        } set: { value in
            guard store.autoGroupWindows, let index = store.appRules.firstIndex(where: { $0.id == rule.id }) else { return }
            store.appRules[index][keyPath: path] = value
        }
    }
}

struct ListButtons: View {
    let noun: String
    let canRemove: Bool
    var canAdd = true
    let add: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: add) { Image(systemName: "plus").frame(width: 28, height: 22) }
                .disabled(!canAdd)
                .help("Añadir " + noun)
            Divider()
            Button(action: remove) { Image(systemName: "minus").frame(width: 28, height: 22) }
                .disabled(!canRemove)
                .help("Quitar " + noun)
            Spacer()
        }
        .frame(height: 22)
        .buttonStyle(.borderless)
    }
}

private struct AppList: View {
    @Environment(\.isEnabled) private var isEnabled
    @Binding var entries: [String: String]
    var unavailable: Set<String> = []
    var excluded: Set<String> = []
    @State private var conflict = false
    @State private var selection = Set<String>()
    @State private var targeted = false

    private var apps: [AppEntry] {
        entries.map { id, path in
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) ?? URL(fileURLWithPath: path)
            return AppEntry(id: id, url: url)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            List(apps, selection: $selection) { app in
                HStack {
                    Image(nsImage: app.icon)
                    Text(app.name).lineLimit(1)
                    if excluded.contains(app.id) {
                        Spacer()
                        Text("Excluida").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .help(app.url.path)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .overlay {
                if entries.isEmpty {
                    Text("Arrastra apps aquí o pulsa + para añadirlas.")
                        .foregroundStyle(.secondary)
                        .allowsHitTesting(false)
                }
            }
            ListButtons(noun: "apps", canRemove: !selection.isEmpty, add: showMenu) {
                entries = entries.filter { !selection.contains($0.key) }
                selection.removeAll()
            }
        }
        .overlay(Rectangle().strokeBorder(targeted ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: targeted ? 2 : 1))
        .dropDestination(for: URL.self) { urls, _ in
            add(urls)
        } isTargeted: { targeted = $0 }
        .alert("Alguna app ya pertenece a otro grupo", isPresented: $conflict) {
            Button("Aceptar") {}
        } message: {
            Text("Quítala de su grupo actual antes de añadirla aquí.")
        }
    }

    @discardableResult
    private func add(_ urls: [URL]) -> Bool {
        guard isEnabled else { return false }
        var updated = entries
        var added = Set<String>()
        for url in urls {
            guard url.isFileURL, url.pathExtension.lowercased() == "app",
                  let bundle = Bundle(url: url), bundle.executableURL != nil,
                  let id = bundle.bundleIdentifier, id != Bundle.main.bundleIdentifier,
                  entries[id] == nil else { continue }
            if unavailable.contains(id) { conflict = true; continue }
            updated[id] = url.path
            added.insert(id)
        }
        guard !added.isEmpty else { return false }
        entries = updated
        selection = added
        return true
    }

    private func showMenu() {
        let menu = NSMenu()
        var seen = unavailable.union(entries.keys)
        let running = NSWorkspace.shared.runningApplications.compactMap { app -> AppEntry? in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier,
                  id != Bundle.main.bundleIdentifier, let url = app.bundleURL,
                  seen.insert(id).inserted else { return nil }
            return AppEntry(id: id, url: url)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for app in running {
            let item = menu.addItem(withTitle: app.name, action: nil, keyEquivalent: "")
            item.image = app.icon
            item.representedObject = app.url
        }
        if !running.isEmpty { menu.addItem(.separator()) }
        let other = menu.addItem(withTitle: "Otra…", action: nil, keyEquivalent: "")
        let choice = MenuChoice()
        for item in menu.items where !item.isSeparatorItem {
            item.target = choice
            item.action = #selector(MenuChoice.choose(_:))
        }
        guard menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil),
              let item = choice.item else { return }
        if item === other {
            let panel = NSOpenPanel()
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.allowedContentTypes = [.applicationBundle]
            panel.allowsMultipleSelection = true
            panel.canChooseDirectories = false
            if panel.runModal() == .OK { add(panel.urls) }
        } else if let url = item.representedObject as? URL {
            add([url])
        }
    }
}

private struct AppEntry: Identifiable {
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
private final class MenuChoice: NSObject {
    private(set) var item: NSMenuItem?

    @objc func choose(_ sender: NSMenuItem) {
        item = sender
    }
}
