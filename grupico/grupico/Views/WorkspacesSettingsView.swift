import SwiftUI

struct WorkspacesSettingsView: View {
    @Bindable var store: WorkspaceStore
    @State private var selectedID: UUID?

    private var selectedIndex: Int? { store.workspaces.firstIndex { $0.id == selectedID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Activar espacios de trabajo", isOn: $store.workspacesEnabled)
                .toggleStyle(.checkbox)
            Text("Cambia todos los grupos con ⌘1…⌘9 o seleccionando una pestaña de un espacio de trabajo.")
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 16) {
                workspaceList
                    .frame(width: 225)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Pestañas del espacio").fontWeight(.medium)
                    if let index = selectedIndex {
                        WorkspaceEditor(workspace: binding(store.workspaces[index]))
                            .id(store.workspaces[index].id)
                    } else {
                        Text("Selecciona o crea un espacio para añadir palabras clave.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .border(Color(nsColor: .separatorColor))
                    }
                }
            }
            .disabled(!store.workspacesEnabled)
            Text("Se busca en el título visible, sin distinguir mayúsculas. Basta una palabra clave; los grupos sin coincidencias conservan su pestaña.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear {
            if selectedIndex == nil { selectedID = store.workspaces.first?.id }
        }
    }

    private var workspaceList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Espacios de trabajo").fontWeight(.medium)
            VStack(spacing: 0) {
                List(store.workspaces, selection: $selectedID) { workspace in
                    HStack(spacing: 8) {
                        if let index = store.workspaces.firstIndex(where: { $0.id == workspace.id }) {
                            Text("⌘\(index + 1)").monospacedDigit().foregroundStyle(.secondary)
                        }
                        Text(workspace.name.isEmpty ? "Sin nombre" : workspace.name).lineLimit(1)
                    }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
                .overlay {
                    if store.workspaces.isEmpty {
                        Text("Pulsa + para crear un espacio")
                            .font(.callout).foregroundStyle(.secondary).allowsHitTesting(false)
                    }
                }
                HStack(spacing: 0) {
                    ListButtons(noun: "espacio de trabajo", canRemove: selectedIndex != nil,
                                canAdd: store.workspaces.count < 9,
                                add: addWorkspace, remove: removeWorkspace)
                    Button { moveWorkspace(by: -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(selectedIndex == nil || selectedIndex == 0)
                        .help("Subir espacio de trabajo")
                        .accessibilityLabel("Subir espacio de trabajo")
                    Button { moveWorkspace(by: 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(selectedIndex == nil || selectedIndex == store.workspaces.count - 1)
                        .help("Bajar espacio de trabajo")
                        .accessibilityLabel("Bajar espacio de trabajo")
                }
                .buttonStyle(.borderless)
                .padding(.trailing, 8)
            }
            .border(Color(nsColor: .separatorColor))
            Text("El orden asigna los atajos (máximo 9).")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func binding(_ workspace: WorkspaceDefinition) -> Binding<WorkspaceDefinition> {
        Binding {
            store.workspaces.first { $0.id == workspace.id } ?? workspace
        } set: { value in
            guard store.workspacesEnabled,
                  let index = store.workspaces.firstIndex(where: { $0.id == workspace.id }) else { return }
            store.workspaces[index] = value
        }
    }

    private func addWorkspace() {
        guard store.workspacesEnabled, store.workspaces.count < 9 else { return }
        var number = store.workspaces.count + 1
        while store.workspaces.contains(where: { $0.name == "Espacio \(number)" }) { number += 1 }
        let workspace = WorkspaceDefinition(name: "Espacio \(number)")
        store.workspaces.append(workspace)
        selectedID = workspace.id
    }

    private func removeWorkspace() {
        guard store.workspacesEnabled, let index = selectedIndex else { return }
        store.workspaces.remove(at: index)
        selectedID = store.workspaces.isEmpty ? nil : store.workspaces[min(index, store.workspaces.count - 1)].id
    }

    private func moveWorkspace(by offset: Int) {
        guard store.workspacesEnabled, let index = selectedIndex,
              store.workspaces.indices.contains(index + offset) else { return }
        store.workspaces.swapAt(index, index + offset)
    }
}

private struct WorkspaceEditor: View {
    @Binding var workspace: WorkspaceDefinition
    @State private var selection = Set<UUID>()
    @FocusState private var focusedKeyword: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Nombre del espacio", text: $workspace.name)
                .accessibilityLabel("Nombre del espacio de trabajo")
            Text("Palabras clave").font(.callout)
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    List($workspace.keywords, selection: $selection) { $keyword in
                        TextField("Ej. inspi", text: $keyword.text)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Palabra clave")
                            .focused($focusedKeyword, equals: keyword.id)
                            .padding(.vertical, 3)
                    }
                    .listStyle(.bordered(alternatesRowBackgrounds: true))
                    .overlay {
                        if workspace.keywords.isEmpty {
                            Text("Pulsa + para añadir palabras clave.")
                                .foregroundStyle(.secondary).allowsHitTesting(false)
                        }
                    }
                    .onChange(of: workspace.keywords.count) { old, new in
                        guard new > old, let id = workspace.keywords.last?.id else { return }
                        proxy.scrollTo(id)
                        focusedKeyword = id
                    }
                }
                ListButtons(noun: "palabra clave", canRemove: !selection.isEmpty) {
                    let keyword = WorkspaceKeyword()
                    workspace.keywords.append(keyword)
                    selection = [keyword.id]
                } remove: {
                    focusedKeyword = nil
                    workspace.keywords.removeAll { selection.contains($0.id) }
                    selection.removeAll()
                }
            }
            .border(Color(nsColor: .separatorColor))
        }
        .onChange(of: focusedKeyword) { _, id in
            if let id { selection = [id] }
        }
    }
}
