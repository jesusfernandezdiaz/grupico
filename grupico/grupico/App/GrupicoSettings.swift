import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct GrupicoSettings: View {
    let store: WorkspaceStore

    var body: some View {
        TabView {
            Color.clear.tabItem { Label("General", systemImage: "gearshape") }
            Color.clear.tabItem { Label("Apariencia", systemImage: "paintpalette") }
            ExcludedAppsView(store: store)
                .tabItem { Label("Apps excluidas", systemImage: "minus.circle") }
        }
        .frame(width: 480, height: 340)
    }
}

private struct ExcludedAppsView: View {
    let store: WorkspaceStore
    @State private var selection = Set<String>()
    @State private var targeted = false

    private var apps: [AppEntry] {
        store.excludedApps.map { id, path in
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) ?? URL(fileURLWithPath: path)
            return AppEntry(id: id, url: url)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Grupico no juntará automáticamente las ventanas de estas apps.")
            VStack(spacing: 0) {
                List(apps, selection: $selection) { app in
                    HStack {
                        Image(nsImage: app.icon)
                        Text(app.name)
                    }
                    .help(app.url.path)
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
                .overlay {
                    if store.excludedApps.isEmpty {
                        Text("Arrastra apps aquí o pulsa + para añadirlas.")
                            .foregroundStyle(.secondary)
                            .allowsHitTesting(false)
                    }
                }
                HStack(spacing: 0) {
                    Button(action: showMenu) {
                        Image(systemName: "plus").frame(width: 28, height: 22)
                    }
                    .help("Añadir apps")
                    Divider()
                    Button {
                        store.excludedApps = store.excludedApps.filter { !selection.contains($0.key) }
                        selection.removeAll()
                    } label: {
                        Image(systemName: "minus").frame(width: 28, height: 22)
                    }
                    .disabled(selection.isEmpty)
                    .help("Quitar apps seleccionadas")
                    Spacer()
                }
                .frame(height: 22)
                .buttonStyle(.borderless)
            }
            .overlay(Rectangle().strokeBorder(targeted ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: targeted ? 2 : 1))
            .dropDestination(for: URL.self) { urls, _ in
                add(urls)
            } isTargeted: { targeted = $0 }
        }
        .padding(20)
    }

    @discardableResult
    private func add(_ urls: [URL]) -> Bool {
        var entries = store.excludedApps
        var added = Set<String>()
        for url in urls {
            guard url.isFileURL, url.pathExtension.lowercased() == "app",
                  let bundle = Bundle(url: url), bundle.executableURL != nil,
                  let id = bundle.bundleIdentifier, id != Bundle.main.bundleIdentifier,
                  entries[id] == nil else { continue }
            entries[id] = url.path
            added.insert(id)
        }
        guard !added.isEmpty else { return false }
        store.excludedApps = entries
        selection = added
        return true
    }

    private func showMenu() {
        let menu = NSMenu()
        var seen = Set(store.excludedApps.keys)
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
