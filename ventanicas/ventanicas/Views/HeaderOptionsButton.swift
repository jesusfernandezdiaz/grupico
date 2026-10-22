import AppKit
import SwiftUI

/// A native menu button remains clickable in the nonactivating header, while
/// the surrounding header continues to handle group dragging.
struct HeaderOptionsButton: NSViewRepresentable {
    let group: Ventanica
    let store: WorkspaceStore

    func makeNSView(context: Context) -> HeaderOptionsControl { HeaderOptionsControl() }

    func updateNSView(_ button: HeaderOptionsControl, context: Context) {
        button.group = group
        button.store = store
    }
}

@MainActor
final class HeaderOptionsControl: NSButton {
    weak var group: Ventanica?
    weak var store: WorkspaceStore?
    private weak var registeredPanel: VentanicaPanel?

    init() {
        super.init(frame: .zero)
        setButtonType(.momentaryPushIn)
        bezelStyle = .inline
        isBordered = false
        imagePosition = .imageOnly
        image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: "Opciones de la ventanica")?
            .withSymbolConfiguration(.init(pointSize: 18, weight: .regular))
        title = ""
        toolTip = "Opciones de la ventanica"
        setAccessibilityLabel("Opciones de la ventanica")
        target = self
        action = #selector(showOptions)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        registeredPanel?.unregisterHeaderControl(self)
        registeredPanel = window as? VentanicaPanel
        registeredPanel?.registerHeaderControl(self)
    }

    override func mouseDown(with event: NSEvent) {
        NSApp.preventWindowOrdering()
        // NSButton/NSMenu track the mouse synchronously. Do not activate a
        // grouped app after tracking, which would dismiss the menu or picker.
        (window as? VentanicaPanel)?.suppressActivationForMouseSequence()
        super.mouseDown(with: event)
    }

    @objc private func showOptions() {
        guard let group else { return }
        let menu = NSMenu(title: "Opciones de la ventanica")
        menu.autoenablesItems = false
        let hint = NSMenuItem(title: "Control + arrastrar para añadir ventanas", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)
        menu.addItem(.separator())
        addItem("Elegir color…", action: #selector(chooseColor), to: menu)
        if group.tintColor != nil {
            addItem("Restablecer color", action: #selector(resetColor), to: menu)
        }
        menu.addItem(.separator())
        addItem("Separar todas las ventanas", action: #selector(dissolve), to: menu)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: self)
    }

    private func addItem(_ title: String, action: Selector, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
    }

    @objc private func chooseColor() {
        if let group { store?.chooseColor(for: group) }
    }

    @objc private func resetColor() {
        if let group { store?.resetColor(for: group) }
    }

    @objc private func dissolve() {
        if let group { store?.dissolve(group) }
    }
}
