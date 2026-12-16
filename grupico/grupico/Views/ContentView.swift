import SwiftUI

struct ContentView: View {
    let store: WorkspaceStore

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 8) {
                Label("GRUPICO", systemImage: "rectangle.on.rectangle")
                    .font(.system(size: 11, weight: .bold, design: .rounded)).tracking(2).foregroundStyle(.secondary)
                Text("Una cabecera.\nTodas tus ventanas.")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                Text("Tu escritorio, con la sencillez de las pestañas.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 20) {
                instruction("1", title: "Mantén Control", detail: "Arrastra una ventana por su barra de título.")
                instruction("2", title: "Suéltala sobre otra", detail: "Se agrupan directamente al soltar con Control.")
                instruction("3", title: "Cambia de pestaña", detail: "Añade más ventanas con el mismo gesto.")
            }
            if !store.hasAccess {
                HStack(spacing: 14) {
                    Image(systemName: "hand.raised").font(.title2).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Un permiso para coordinar tus ventanas").font(.headline)
                        Text("Activa Grupico en Ajustes del Sistema → Privacidad y seguridad → Accesibilidad. Se detectará automáticamente.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button("Activar Accesibilidad") { store.requestAccess() }.buttonStyle(.borderedProminent)
                }
                .padding(18).background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            }
            if let message = store.message {
                HStack(alignment: .top) {
                    Label(message, systemImage: "info.circle").font(.callout).textSelection(.enabled)
                    Spacer()
                    Button { store.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain).help("Cerrar aviso")
                }.padding(14).background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            }
            if !store.recoveryWindows.isEmpty {
                Button("Recuperar \(store.recoveryWindows.count) ventanas pendientes") { store.recoverWindows() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(32)
        .frame(width: 740)
        .fixedSize(horizontal: false, vertical: true)
        .background(.background)
    }

    private func instruction(_ number: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Text(number).font(.system(size: 11, weight: .bold, design: .rounded))
                    .frame(width: 21, height: 21).background(.tint.opacity(0.12), in: Circle()).foregroundStyle(.tint)
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
