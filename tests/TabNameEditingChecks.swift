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
            store.groups = [group]
            let panel = VentanicaPanel(contentRect: CGRect(x: 100, y: 200, width: 400, height: 28),
                                      styleMask: VentanicaPanel.frameStyle, backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            let strip = NativeTabStripView(group: group, store: store)
            strip.frame = CGRect(x: 0, y: 0, width: 400, height: 28)
            panel.contentView = strip
            strip.configure(windows: group.windows, selectedID: member.id, tint: nil,
                            controls: TabControls(icon: true, closeButton: true), workspaces: [])
            panel.orderFront(nil)
            panel.contentView?.layoutSubtreeIfNeeded()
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
            strip.configure(windows: group.windows, selectedID: member.id, tint: .blue,
                            controls: TabControls(icon: false, closeButton: false), workspaces: [])
            strip.layoutSubtreeIfNeeded()
            if panel.inlineEditor !== field || field.stringValue != "Proyecto" {
                failures.append("refresh destroyed the draft")
            }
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
            let result = failures.isEmpty ? "PASS: double click, hit testing, draft preservation during live updates, model save and empty-name reset" : "FAIL: " + failures.joined(separator: "; ")
            try? result.write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
            app.terminate(nil)
        }
        app.run()
    }
}
