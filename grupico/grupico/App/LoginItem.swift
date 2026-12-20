import AppKit
import ServiceManagement
import SwiftUI

@Observable @MainActor
final class LoginItem {
    private(set) var enabled = SMAppService.mainApp.status == .enabled

    func refresh() {
        enabled = SMAppService.mainApp.status == .enabled
    }

    func setEnabled(_ requested: Bool) {
        let service = SMAppService.mainApp
        defer { refresh() }
        do {
            if requested {
                if service.status != .enabled && service.status != .requiresApproval {
                    try service.register()
                }
                if service.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                }
            } else if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            }
        } catch {
            if requested && service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
                return
            }
            DispatchQueue.main.async {
                let alert = NSAlert(error: error)
                alert.messageText = "No se pudo cambiar el inicio automático de Grupico"
                alert.informativeText = error.localizedDescription
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }
}

struct LoginItemToggle: View {
    let loginItem: LoginItem

    var body: some View {
        Toggle("Abrir al iniciar sesión", isOn: Binding(
            get: { loginItem.enabled },
            set: { loginItem.setEnabled($0) }
        ))
        .onAppear { loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }
}
