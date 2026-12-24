import AppKit
import ApplicationServices

@main
struct SettingsChecks {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
            try? "FAIL: settings checks timed out".write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
            app.terminate(nil)
        }
        Task { @MainActor in
            let resultPath = CommandLine.arguments[1]
            let defaults = UserDefaults.standard
            let domain = Bundle.main.bundleIdentifier!
            defaults.removePersistentDomain(forName: domain)
            var failures: [String] = []
            func check(_ condition: @autoclosure () -> Bool, _ message: String) {
                if !condition() { failures.append(message) }
            }
            @MainActor func descendants<T: NSView>(_ view: NSView, _ type: T.Type) -> [T] {
                ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { descendants($0, type) }
            }
            @MainActor func button(_ view: NSView, _ label: String) -> NSButton {
                guard let button = descendants(view, NSButton.self).first(where: { $0.title == label || $0.toolTip == label }) else {
                    fatalError("Missing button: \(label)")
                }
                return button
            }
            @MainActor func tableField(_ table: SettingsTable, column: Int = 0, row: Int) -> NSTextField {
                (table.table.view(atColumn: column, row: row, makeIfNecessary: true) as! NSTableCellView).textField!
            }
            @MainActor func input(_ field: NSTextField, _ value: String) {
                field.window?.makeFirstResponder(field)
                field.selectText(nil)
                guard let editor = field.currentEditor() as? NSTextView else { fatalError("No field editor") }
                editor.insertText(value, replacementRange: editor.selectedRange())
            }
            func settle() async {
                try? await Task.sleep(for: .milliseconds(50))
            }
            let outputDir = URL(fileURLWithPath: resultPath).deletingLastPathComponent()
            @MainActor func snapshot(_ window: NSWindow, _ name: String) {
                guard let view = window.contentView?.superview else { return }
                view.layoutSubtreeIfNeeded()
                guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                if let data = bitmap.representation(using: .png, properties: [:]) {
                    try? data.write(to: outputDir.appendingPathComponent("settings-\(name).png"))
                }
            }
            let store = WorkspaceStore()
            let settings = GrupicoSettingsWindowController(store: store)
            settings.present()
            guard let window = settings.window,
                  let tabs = window.contentViewController as? NSTabViewController else { fatalError("No AppKit settings window") }
            settings.present()
            check(settings.window === window, "opening settings duplicated the window")
            check(window.collectionBehavior.contains(.moveToActiveSpace)
                  && !window.collectionBehavior.contains(.canJoinAllSpaces),
                  "settings must move to the current desktop on presentation")
            check(tabs.tabViewItems.count == 5 && tabs.tabStyle == .toolbar, "settings navigation is not a native toolbar")
            await settle()
            let general = tabs.tabViewItems[0].viewController!.view
            button(general, "Cambiar de pestaña usando ⌘1, ⌘2, etc").performClick(nil)
            check(!store.tabShortcutsEnabled && defaults.object(forKey: "tabShortcutsEnabled") as? Bool == false,
                  "keyboard shortcut preference not persisted")
            snapshot(window, "general")

            tabs.selectedTabViewItemIndex = 1
            await settle()
            let appearance = tabs.tabViewItems[1].viewController!.view
            check(button(appearance, "Mostrar badge en las pestañas").state == .on, "badges must be enabled by default")
            button(appearance, "Mostrar badge en las pestañas").performClick(nil)
            check(defaults.object(forKey: "showTabBadge") as? Bool == false, "badge preference not persisted")
            let restoredSettings = GrupicoSettingsWindowController(store: store)
            let restoredTabs = restoredSettings.window!.contentViewController as! NSTabViewController
            restoredTabs.selectedTabViewItemIndex = 1
            let restoredAppearance = restoredTabs.tabViewItems[1].viewController!.view
            check(button(restoredAppearance, "Mostrar badge en las pestañas").state == .off,
                  "new settings controller did not restore disabled badges")
            restoredSettings.window?.close()
            button(appearance, "Mostrar badge en las pestañas").performClick(nil)
            check(defaults.object(forKey: "showTabBadge") as? Bool == true, "badges could not be reenabled")
            button(appearance, "Mostrar icono en la pestaña").performClick(nil)
            check(defaults.object(forKey: "showTabIcon") as? Bool == false, "appearance setting not persisted")
            button(appearance, "El botón cerrar cierra la ventana").performClick(nil)
            check(defaults.bool(forKey: "tabButtonClosesWindow"), "radio button did not persist its action")
            button(appearance, "Mostrar botón cerrar").performClick(nil)
            check(!button(appearance, "El botón cerrar cierra la ventana").isEnabled, "hidden close button left its action enabled")
            button(appearance, "Mostrar botón cerrar").performClick(nil)
            snapshot(window, "appearance")

            tabs.selectedTabViewItemIndex = 2
            await settle()
            let ruleTabs = tabs.tabViewItems[2].viewController!.children[0] as! NSTabViewController
            let ruleView = ruleTabs.tabViewItems[0].viewController!.view
            button(ruleView, "Añadir regla").performClick(nil)
            await settle()
            let ruleTable = descendants(ruleView, SettingsTable.self)[0]
            check(store.renameRules.count == 1, "could not add a rename rule")
            let keyword = tableField(ruleTable, column: 0, row: 0)
            input(keyword, "github.com")
            let editor = keyword.currentEditor()
            let selectedRange = (editor as? NSTextView)?.selectedRange()
            store.renameRules[0].color = RuleColor(.systemBlue)
            await settle()
            check(keyword.currentEditor() === editor && (editor as? NSTextView)?.selectedRange() == selectedRange,
                  "live refresh replaced the text editor or its selection")
            check(store.renameRules[0].keyword == "github.com", "keyword edit not saved immediately")
            let replacement = tableField(ruleTable, column: 1, row: 0)
            input(replacement, "Código")
            window.makeFirstResponder(nil)
            check(store.renameRules[0].replacement == "Código", "replacement edit not saved")
            let saved = defaults.data(forKey: "tabRenameRules").flatMap { try? JSONDecoder().decode([TabRenameRule].self, from: $0) }
            check(saved?.first?.replacement == "Código", "rule edits did not persist")
            let colorButton = descendants(ruleView, NSButton.self).first { $0.accessibilityLabel() == "Elegir color de la pestaña" }!
            colorButton.performClick(nil)
            let colorPanel = NSColorPanel.shared
            check(colorPanel.isVisible, "rule color button did not open the native color panel")
            colorPanel.color = .systemOrange
            await settle()
            check(store.renameRules[0].color == RuleColor(.systemOrange), "color panel did not update its rule")
            button(ruleView, "Quitar color de la regla").performClick(nil)
            check(!colorPanel.isVisible, "clearing a rule color left its picker active")
            await settle()
            check(store.renameRules[0].color == nil, "clear color did not update rule")
            button(ruleView, "Añadir regla").performClick(nil)
            await settle()
            ruleTable.select(store.renameRules.map { AnyHashable($0.id) })
            button(ruleView, "Quitar regla").performClick(nil)
            await settle()
            check(store.renameRules.isEmpty, "multiple rule selection was not removed")
            button(ruleView, "Añadir regla").performClick(nil)
            await settle()
            input(tableField(ruleTable, column: 0, row: 0), "github.com")
            input(tableField(ruleTable, column: 1, row: 0), "Código")
            window.makeFirstResponder(nil)
            store.renameRules[0].color = RuleColor(.systemBlue)
            await settle()
            snapshot(window, "rules")

            ruleTabs.selectedTabViewItemIndex = 1
            await settle()
            let groupingView = ruleTabs.tabViewItems[1].viewController!.view
            button(groupingView, "Añadir grupo").performClick(nil)
            await settle()
            let groupApps = descendants(groupingView, SettingsAppList.self)[0]
            let groupList = descendants(groupingView, SettingsTable.self).first { $0 !== groupApps.list }!
            let groupName = tableField(groupList, row: 0)
            check(groupName.currentEditor() != nil, "new group name is not selected for inline editing")
            input(groupName, "Desarrollo")
            let groupEditor = groupName.currentEditor()
            await settle()
            check(groupName.currentEditor() === groupEditor, "renaming a group interrupted inline editing")
            window.makeFirstResponder(nil)
            await settle()
            check(store.appRules.first?.name == "Desarrollo", "group name edit not saved")
            let finder = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.finder")!
            check(groupApps.add([finder]), "could not add an application to group")
            check(!groupApps.add([finder]), "duplicate application was accepted")
            check(!groupApps.add([URL(fileURLWithPath: "/tmp/not-an-app.txt")]), "non application URL was accepted")
            let firstGroupID = store.appRules[0].id
            button(groupingView, "Añadir grupo").performClick(nil)
            await settle()
            window.makeFirstResponder(nil)
            check(!groupApps.add([finder]), "application was accepted in two groups")
            if let sheet = window.attachedSheet { window.endSheet(sheet); sheet.orderOut(nil) }
            await settle()
            // Begin editing a different row without selecting it first. Editing
            // must select its group and keep the field editor alive on refresh.
            let firstGroupName = tableField(groupList, row: 0)
            input(firstGroupName, "Desarrollo actualizado")
            await settle()
            check(groupList.selectedIDs == [AnyHashable(firstGroupID)] && firstGroupName.currentEditor() != nil,
                  "editing another group lost focus or did not select its apps")
            check(store.appRules[0].name == "Desarrollo actualizado" && store.appRules[1].name != "Desarrollo actualizado",
                  "inline rename changed the wrong group")
            window.makeFirstResponder(nil)
            await settle()
            button(groupingView, "Agrupar ventanas automáticamente").performClick(nil)
            await settle()
            check(!store.autoGroupWindows && !groupList.addButton.isEnabled && !tableField(groupList, row: 0).isEnabled && !groupApps.isEnabled,
                  "disabled grouping still allows editing")
            check(!groupApps.add([finder]), "disabled application list accepted a drop")
            button(groupingView, "Agrupar ventanas automáticamente").performClick(nil)
            await settle()
            snapshot(window, "groups")

            tabs.selectedTabViewItemIndex = 4
            await settle()
            let excludedView = tabs.tabViewItems[4].viewController!.view
            let excluded = descendants(excludedView, SettingsAppList.self)[0]
            check(excluded.add([finder]), "could not exclude application")
            await settle()
            check(store.excludedApps["com.apple.finder"] != nil, "exclusion not saved")
            snapshot(window, "excluded")
            tabs.selectedTabViewItemIndex = 2
            await settle()
            check(descendants(groupingView, NSTextField.self).contains { $0.stringValue == "Excluida" && !$0.isHidden },
                  "group did not refresh its excluded app badge")

            tabs.selectedTabViewItemIndex = 3
            await settle()
            let workspaceView = tabs.tabViewItems[3].viewController!.view
            button(workspaceView, "Añadir espacio de trabajo").performClick(nil)
            await settle()
            let workspaceList = descendants(workspaceView, SettingsTable.self).first { $0.table.tableColumns[0].identifier.rawValue == "workspace" }!
            let workspaceName = tableField(workspaceList, row: 0)
            check(workspaceName.currentEditor() != nil, "new workspace name is not selected for inline editing")
            input(workspaceName, "Proyecto")
            let workspaceEditor = workspaceName.currentEditor()
            await settle()
            check(workspaceName.currentEditor() === workspaceEditor, "renaming a workspace interrupted inline editing")
            window.makeFirstResponder(nil)
            button(workspaceView, "Añadir palabra clave").performClick(nil)
            await settle()
            let keywordList = descendants(workspaceView, SettingsTable.self).first { $0.table.tableColumns[0].identifier.rawValue == "keyword" }!
            input(tableField(keywordList, column: 0, row: 0), "inspi")
            window.makeFirstResponder(nil)
            button(workspaceView, "Añadir palabra clave").performClick(nil)
            await settle()
            input(tableField(keywordList, column: 0, row: 1), "github.com")
            window.makeFirstResponder(nil)
            let projectID = store.workspaces[0].id
            check(store.workspaces[0].name == "Proyecto" && store.workspaces[0].keywords.map(\.text) == ["inspi", "github.com"],
                  "workspace name or keywords not saved")
            button(workspaceView, "Añadir espacio de trabajo").performClick(nil)
            await settle()
            input(tableField(workspaceList, row: 1), "Personal")
            window.makeFirstResponder(nil)
            let personalID = store.workspaces[1].id
            button(workspaceView, "Subir espacio de trabajo").performClick(nil)
            await settle()
            check(store.workspaces.map(\.id) == [personalID, projectID] && tableField(workspaceList, row: 0).stringValue == "Personal"
                  && workspaceList.selectedIDs == [AnyHashable(personalID)],
                  "workspace move lost order or selection")
            button(workspaceView, "Bajar espacio de trabajo").performClick(nil)
            await settle()
            check(store.workspaces.map(\.id) == [projectID, personalID], "workspace downward move failed")
            button(workspaceView, "Quitar espacio de trabajo").performClick(nil)
            await settle()
            check(store.workspaces.count == 1 && tableField(workspaceList, row: 0).stringValue == "Proyecto"
                  && workspaceList.selectedIDs == [AnyHashable(projectID)], "workspace removal lost adjacent selection")
            keywordList.select(store.workspaces[0].keywords.map { AnyHashable($0.id) })
            button(workspaceView, "Quitar palabra clave").performClick(nil)
            await settle()
            check(store.workspaces[0].keywords.isEmpty, "multiple keyword removal failed")
            button(workspaceView, "Añadir palabra clave").performClick(nil)
            await settle()
            input(tableField(keywordList, column: 0, row: 0), "inspi")
            window.makeFirstResponder(nil)
            snapshot(window, "workspaces")
            let persisted = defaults.data(forKey: "workspaces").flatMap { try? JSONDecoder().decode([WorkspaceDefinition].self, from: $0) }
            check(persisted == store.workspaces, "workspace edits did not persist")

            window.close()
            settings.present()
            check(settings.window === window && window.isVisible, "closed settings window could not reopen")
            window.close()
            // An application AX element has no window minimization/geometry:
            // restoration must fail without modifying any real app window.
            let unrestorable = ManagedWindow(id: CGWindowID.max,
                element: AXUIElementCreateApplication(getpid()), pid: getpid(),
                appName: "Quit check", title: "", originalFrame: .zero, originallyMinimized: false)
            check(!store.accessibility.restore(unrestorable, timeout: 0.01), "quit failure fixture unexpectedly restored")
            store.groups.append(Ventanica(windows: [unrestorable], name: "Quit check"))
            store.prepareToQuit()
            check(store.groups.isEmpty && store.recoveryWindows.isEmpty,
                  "an unrestorable window prevented quit cleanup")
            check(!store.canActivateFromFrame, "quitting left window activation enabled")
            store.prepareToQuit()
            defaults.removePersistentDomain(forName: domain)
            let result = failures.isEmpty ? "PASS: native settings, live editing, persistence, reopen and unconditional quit with an unrestorable window" : "FAIL: " + failures.joined(separator: "; ")
            try? result.write(toFile: resultPath, atomically: true, encoding: .utf8)
            app.terminate(nil)
        }
        app.run()
    }
}
