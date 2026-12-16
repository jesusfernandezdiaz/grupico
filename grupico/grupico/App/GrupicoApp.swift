import AppKit
import SwiftUI

@main
struct GrupicoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = WorkspaceStore()

    var body: some Scene {
        WindowGroup("Grupico", id: "main") {
            ContentView(store: store)
                .task { delegate.store = store; store.start() }
        }
        .defaultSize(width: 740, height: 620)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandMenu("Grupico") {
                StyleMenu(store: store)
                Toggle("Detectar Control + arrastrar", isOn: $store.monitoringEnabled)
                Button("Separar todos los grupos") { store.dissolveAll() }.disabled(store.groups.isEmpty)
            }
        }
        MenuBarExtra("Grupico", systemImage: "rectangle.on.rectangle") {
            StatusMenu(store: store)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: WorkspaceStore?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard store?.prepareToQuit() != false else {
            let alert = NSAlert()
            alert.messageText = "Quedan ventanas por restaurar"
            alert.informativeText = "Comprueba el permiso de Accesibilidad y que las apps respondan. Grupico seguirá abierto para que puedas recuperar las ventanas."
            alert.runModal()
            return .terminateCancel
        }
        return .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

private struct StatusMenu: View {
    let store: WorkspaceStore
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Abrir Grupico") { NSApp.activate(ignoringOtherApps: true); openWindow(id: "main") }
        Divider()
        if !store.hasAccess { Button("Activar Accesibilidad…") { store.requestAccess() } }
        Button("Agrupar apps en grupos") { store.groupAppsInGrupico() }
            .disabled(!store.hasAccess || store.isGroupingApps)
        Toggle("Detectar Control + arrastrar", isOn: Bindable(store).monitoringEnabled)
        StyleMenu(store: store)
        ForEach(store.groups) { group in Button(group.name) { store.show(group) } }
        Divider()
        Button("Separar todas") { store.dissolveAll() }.disabled(store.groups.isEmpty)
        Button("Salir de Grupico") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

private struct StyleMenu: View {
    let store: WorkspaceStore

    var body: some View {
        Menu("Estilo de grupo") {
            Picker("Estilo", selection: Bindable(store).style) {
                ForEach(VentanicaStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }
}
