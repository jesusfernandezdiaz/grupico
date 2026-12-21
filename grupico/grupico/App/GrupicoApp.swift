import AppKit
import SwiftUI

@main
struct GrupicoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    private var store: WorkspaceStore { delegate.store }

    var body: some Scene {
        WindowGroup("Grupico", id: "main") {
            ContentView(store: store)
        }
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(delegate.needsAccessAtLaunch ? .presented : .suppressed)
        .onChange(of: store.hasAccess) { _, granted in
            if granted {
                dismissWindow(id: "main")
            } else {
                openWindow(id: "main")
            }
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandGroup(replacing: .appSettings) {
                Button("Ajustes…") { delegate.showSettings() }
                    .keyboardShortcut(",")
            }
            CommandMenu("Grupico") {
                Button("Separar todos los grupos") { store.dissolveAll() }.disabled(store.groups.isEmpty)
            }
        }
        MenuBarExtra("Grupico", systemImage: "rectangle.on.rectangle") {
            StatusMenu(store: store, showSettings: delegate.showSettings)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = WorkspaceStore()
    let needsAccessAtLaunch = !AXIsProcessTrusted()
    private lazy var settingsController = GrupicoSettingsWindowController(store: store)

    func showSettings() { settingsController.present() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        store.start()
        if !store.hasAccess { NSApp.activate(ignoringOtherApps: true) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        !store.accessibility.isTrusted
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard store.prepareToQuit() else {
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
    let showSettings: () -> Void
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        if !store.hasAccess {
            Button("Abrir Grupico") { NSApp.activate(ignoringOtherApps: true); openWindow(id: "main") }
            Button("Activar Accesibilidad…") { store.requestAccess() }
            Divider()
        }
        if !store.recoveryWindows.isEmpty {
            Button("Recuperar ventanas pendientes") { store.recoverWindows() }
                .disabled(!store.hasAccess)
        }
        Button("Agrupar apps") { store.groupAppsInGrupico() }
            .disabled(!store.hasAccess || store.isGroupingApps)
        Divider()
        Button("Separar todas") { store.dissolveAll() }.disabled(store.groups.isEmpty)
        Divider()
        LoginItemToggle(loginItem: store.loginItem)
        Button("Ajustes…", action: showSettings)
            .keyboardShortcut(",")
        Button("Salir de Grupico") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
