import AppKit
import ApplicationServices

@main
enum WorkspaceChecks {
    @MainActor static func main() throws {
        let inspiration = WorkspaceDefinition(name: "Inspiración", keywords: [
            WorkspaceKeyword(text: " inspi "), WorkspaceKeyword(text: "desins"), WorkspaceKeyword(text: " \n")
        ])
        let development = WorkspaceDefinition(name: "Desarrollos", keywords: [
            WorkspaceKeyword(text: "desa"), WorkspaceKeyword(text: "develop"), WorkspaceKeyword(text: "crpdp")
        ])
        let workspaces = [inspiration, development]
        let saved = try JSONDecoder().decode([WorkspaceDefinition].self, from: JSONEncoder().encode(workspaces))
        precondition(saved == workspaces, "Names, keywords, IDs and shortcut order must survive persistence")
        precondition(inspiration.matches("Tablero INSPI — Safari"))
        precondition(inspiration.matches("desins — Diseño"))
        precondition(!inspiration.matches("Inicio"))
        precondition(!inspiration.matches(""))
        precondition(!WorkspaceDefinition(name: "Vacío").matches("Inicio"))
        precondition(!WorkspaceDefinition(name: "Vacío", keywords: [.init(text: " \n")]).matches("Inicio"))

        func window(_ id: CGWindowID, _ title: String, customName: String? = nil,
                    automaticName: String? = nil) -> ManagedWindow {
            ManagedWindow(id: id, element: AXUIElementCreateApplication(getpid()), pid: getpid(),
                          appName: "App", title: title, originalFrame: .zero, originallyMinimized: false,
                          automaticRule: automaticName.map { TabRenameRule.Match(name: $0, color: nil) },
                          customName: customName)
        }
        let first = Ventanica(windows: [window(1, "Inicio"), window(2, "DESINS"), window(3, "inspi")], name: "Navegador")
        let second = Ventanica(windows: [window(4, "crpdp"), window(5, "Inspiración")], name: "Editor")
        let unmatched = Ventanica(windows: [window(6, "Correo")], name: "Sin coincidencias")
        let groups = [first, second, unmatched]
        let selections = WorkspaceSelection.matches(saved[0], in: groups)
        precondition(selections == [
            .init(groupID: first.id, windowID: 2), .init(groupID: second.id, windowID: 5)
        ], "Select the first matching tab in every group, regardless of keyword order or selected tab")
        precondition(WorkspaceSelection.matches(saved[1], in: groups) == [.init(groupID: second.id, windowID: 4)])
        precondition(first.selectedID == 1 && second.selectedID == 4 && unmatched.selectedID == 6,
                     "Resolving a shortcut must not perform activation within the event tap")
        first.windows.swapAt(1, 2)
        precondition(WorkspaceSelection.matches(inspiration, in: groups).first?.windowID == 3,
                     "Matching must follow the current tab order")
        let renamed = Ventanica(windows: [
            window(7, "Sin coincidencias", customName: "inspi manual"),
            window(8, "inspi real", customName: "Correo"),
            window(9, "Otro", automaticName: "DESINS automático")
        ], name: "Nombres visibles")
        precondition(WorkspaceSelection.matches(inspiration, in: [renamed]).first?.windowID == 7)
        renamed.windows.removeFirst()
        precondition(WorkspaceSelection.matches(inspiration, in: [renamed]).first?.windowID == 9,
                     "Match the displayed title, including manual and automatic names")
        precondition(WorkspaceSelection.matches(WorkspaceDefinition(name: "Sin claves"), in: groups).isEmpty)
        precondition(WorkspaceSelection.matches(inspiration, in: []).isEmpty)
        print("Workspace checks passed: persistence, case-insensitive keywords, every group, tab order and visible titles.")
    }
}
