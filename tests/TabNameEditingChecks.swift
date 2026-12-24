import AppKit

@main
struct TabNameEditingChecks {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            var failures: [String] = []
            let store = WorkspaceStore()
            let member = ManagedWindow(id: 123, element: AXUIElementCreateApplication(getpid()), pid: getpid(),
                                       appName: "Prueba", title: "Original", originalFrame: .zero, originallyMinimized: false)
            let group = Ventanica(windows: [member], name: "Prueba")
            let sibling = ManagedWindow(id: 124, element: member.element, pid: member.pid, appName: member.appName,
                                        title: "Otra ventana", originalFrame: .zero, originallyMinimized: false)
            let other = ManagedWindow(id: 125, element: member.element, pid: member.pid + 1, appName: "Otra app",
                                      title: "Sin badge", originalFrame: .zero, originallyMinimized: false)
            let otherGroup = Ventanica(windows: [sibling, other], name: "Otro grupo")
            store.groups = [group, otherGroup]
            precondition(DockBadgeService.badgeLabel(nil) == nil)
            precondition(DockBadgeService.badgeLabel(" \n") == nil)
            precondition(DockBadgeService.badgeLabel(" 12 ") == "12")
            precondition(DockBadgeService.badgeLabel("0") == "0", "An explicit zero is still a Dock label")
            precondition(DockBadgeService.badgeLabel("•") == "•")
            precondition(DockBadgeService.badgeLabel("99+") == "99+")
            store.applyDockBadges([member.pid: "12"])
            precondition(group.windows[0].dockBadge == "12" && otherGroup.windows[0].dockBadge == "12",
                         "Every window of the app must receive its badge across groups")
            precondition(otherGroup.windows[1].dockBadge == nil, "Badges must not leak to other apps")
            let panel = VentanicaPanel(contentRect: CGRect(x: 100, y: 200, width: 400, height: 28),
                                      styleMask: VentanicaPanel.frameStyle, backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            let strip = NativeTabStripView(group: group, store: store)
            strip.frame = CGRect(x: 0, y: 0, width: 400, height: 28)
            panel.contentView = strip
            let workspaces = [WorkspaceDefinition(name: "Inspiración", keywords: [WorkspaceKeyword(text: "Original")])]
            strip.configure(windows: group.windows, selectedID: member.id, tint: nil,
                            controls: TabControls(icon: true, closeButton: true), workspaces: workspaces)
            panel.orderFront(nil)
            panel.contentView?.layoutSubtreeIfNeeded()
            func snapshot(_ name: String) {
                strip.layoutSubtreeIfNeeded()
                guard let bitmap = strip.bitmapImageRepForCachingDisplay(in: strip.bounds) else { return }
                strip.cacheDisplay(in: strip.bounds, to: bitmap)
                let url = URL(fileURLWithPath: CommandLine.arguments[1]).deletingLastPathComponent()
                    .appendingPathComponent("tab-badge-\(name).png")
                try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
            }
            snapshot("icon")
            store.applyDockBadges([member.pid: "1"])
            strip.configure(windows: group.windows, selectedID: member.id, tint: nil,
                            controls: TabControls(icon: true, closeButton: true), workspaces: workspaces)
            snapshot("circle-workspace")
            func findCell(_ view: NSView) -> NativeTabCell? {
                if let cell = view as? NativeTabCell { return cell }
                return view.subviews.lazy.compactMap { findCell($0) }.first
            }
            guard let cell = findCell(strip),
                  let down = NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 80, y: 14), modifierFlags: [],
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                               context: nil, eventNumber: 1, clickCount: 2, pressure: 1) else {
                fatalError("Could not construct a tab double-click")
            }
            cell.mouseDown(with: down)
            guard let field = panel.inlineEditor else { fatalError("Double click did not open an editor") }
            let point = cell.convert(CGPoint(x: field.frame.midX, y: field.frame.midY), to: cell.superview)
            if let hit = cell.hitTest(point) {
                if hit !== field && hit !== field.currentEditor() && !hit.isDescendant(of: field) {
                    failures.append("cell intercepts its text editor")
                }
            } else { failures.append("text editor cannot receive clicks") }
            if let editor = field.currentEditor() as? NSTextView {
                editor.insertText("Proyecto", replacementRange: editor.selectedRange())
            }
            // Live title/configuration changes must preserve the draft and keyboard focus.
            group.windows[0].title = "Título nuevo de la app"
            store.applyDockBadges([member.pid: "99+"])
            strip.configure(windows: group.windows, selectedID: member.id, tint: .blue,
                            controls: TabControls(icon: false, closeButton: false), workspaces: [])
            strip.layoutSubtreeIfNeeded()
            if panel.inlineEditor !== field || field.stringValue != "Proyecto" {
                failures.append("refresh destroyed the draft")
            }
            precondition(cell.member.dockBadge == "99+", "Badge changes must reach existing native cells")
            snapshot("hidden-icon-editing")
            let noIcon = TabControls(icon: false, closeButton: false)
            var withoutBadge = cell.member
            withoutBadge.dockBadge = nil
            precondition(NativeTabCell.preferredWidth(for: cell.member, controls: noIcon)
                         > NativeTabCell.preferredWidth(for: withoutBadge, controls: noIcon),
                         "A badge must keep its own slot when app icons are disabled")
            strip.configure(windows: group.windows, selectedID: member.id, tint: .blue,
                            controls: TabControls(icon: false, closeButton: false, badge: false), workspaces: [])
            strip.layoutSubtreeIfNeeded()
            precondition(cell.preferredWidth == NativeTabCell.preferredWidth(for: withoutBadge, controls: noIcon),
                         "Hidden badges must not reserve tab width")
            precondition(panel.inlineEditor === field && field.stringValue == "Proyecto",
                         "Toggling badge visibility interrupted inline editing")
            snapshot("disabled")
            store.applyDockBadges([:])
            precondition(store.groups.flatMap(\.windows).allSatisfy { $0.dockBadge == nil },
                         "Cleared, unavailable and missing Dock items must remove old badges")
            if let editor = field.currentEditor() as? NSTextView {
                editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            }
            if group.windows[0].customName != "Proyecto" || panel.canBecomeKey {
                failures.append("rename was not saved to the model")
            }
            strip.configure(windows: group.windows, selectedID: member.id, tint: nil,
                            controls: TabControls(icon: true, closeButton: true), workspaces: [])
            cell.mouseDown(with: down)
            if let editor = panel.inlineEditor?.currentEditor() as? NSTextView {
                editor.insertText("   ", replacementRange: editor.selectedRange())
                editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            }
            if group.windows[0].customName != nil || group.windows[0].tabName != "Título nuevo de la app" {
                failures.append("empty name did not restore the live title")
            }
            panel.close()
            let result = failures.isEmpty ? "PASS: double click, hit testing, draft preservation during title/badge updates, badge propagation across groups, clearing, hidden icons, model save and empty-name reset" : "FAIL: " + failures.joined(separator: "; ")
            try? result.write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
            app.terminate(nil)
        }
        app.run()
    }
}
