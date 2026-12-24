import AppKit

@MainActor
final class GrupicoSettingsWindowController: NSWindowController, NSWindowDelegate {
    private let store: WorkspaceStore

    init(store: WorkspaceStore) {
        self.store = store
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = []
        let panes: [(String, String, String, NSViewController)] = [
            ("general", "General", "gearshape", GeneralSettingsController(store: store)),
            ("appearance", "Apariencia", "paintpalette", AppearanceSettingsController(store: store)),
            ("rules", "Reglas", "list.bullet.rectangle", RulesSettingsController(store: store)),
            ("workspaces", "Espacios de trabajo", "square.grid.2x2", WorkspacesSettingsController(store: store)),
            ("excluded", "Apps excluidas", "minus.circle", ExcludedAppsSettingsController(store: store))
        ]
        for (id, title, symbol, controller) in panes {
            controller.title = title
            controller.preferredContentSize = NSSize(width: 760, height: 460)
            let item = NSTabViewItem(viewController: controller)
            item.identifier = id
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.title = "Ajustes de Grupico"
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .expanded
        window.toolbar?.displayMode = .iconAndLabel
        window.setContentSize(NSSize(width: 760, height: 460))
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenNone]
        window.setFrameAutosaveName("GrupicoSettings")
        super.init(window: window)
        window.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(refreshLoginItem),
                                               name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func present() {
        store.loginItem.refresh()
        // Transient tab panels must not follow this app's activation from
        // another Space. Reconcile before ordering or activating any window.
        for case let panel as VentanicaPanel in NSApp.windows {
            panel.reconcileSpaceVisibility()
        }
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func refreshLoginItem() { store.loginItem.refresh() }

    func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil)
        for rule in store.renameRules { store.dismissRuleColor(rule.id) }
    }
}

@MainActor
private final class GeneralSettingsController: SettingsPaneController {
    private lazy var login: SettingsButton = SettingsButton("Abrir al iniciar sesión", kind: .switch) { [weak self] in
        guard let self else { return }
        self.store.loginItem.setEnabled(self.login.state == .on)
        self.refresh()
    }
    private lazy var shortcuts: SettingsButton = SettingsButton("Cambiar de pestaña usando ⌘1, ⌘2, etc", kind: .switch) { [weak self] in
        guard let self else { return }
        self.store.tabShortcutsEnabled = self.shortcuts.state == .on
    }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 460))
        let rows = [SettingsUI.formRow("Inicio:", controls: [login]), SettingsUI.separator(),
                    SettingsUI.formRow("Atajos de teclado:", controls: [shortcuts])]
        let stack = SettingsUI.stack(rows, spacing: 20)
        SettingsUI.install(stack, in: view, inset: 28)
        SettingsUI.fillWidth(rows, in: stack)
    }

    override func refresh() {
        login.state = store.loginItem.enabled ? .on : .off
        shortcuts.state = store.tabShortcutsEnabled ? .on : .off
    }
}

@MainActor
private final class AppearanceSettingsController: SettingsPaneController {
    private lazy var icon: SettingsButton = SettingsButton("Mostrar icono en la pestaña", kind: .switch) { [weak self] in
        guard let self else { return }
        UserDefaults.standard.set(self.icon.state == .on, forKey: "showTabIcon")
    }
    private lazy var badge: SettingsButton = SettingsButton("Mostrar badge en las pestañas", kind: .switch) { [weak self] in
        guard let self else { return }
        UserDefaults.standard.set(self.badge.state == .on, forKey: "showTabBadge")
    }
    private lazy var close: SettingsButton = SettingsButton("Mostrar botón cerrar", kind: .switch) { [weak self] in
        guard let self else { return }
        UserDefaults.standard.set(self.close.state == .on, forKey: "showTabCloseButton")
        self.refresh()
    }
    private lazy var closesWindow: SettingsButton = SettingsButton("El botón cerrar cierra la ventana", kind: .radio) { [weak self] in
        UserDefaults.standard.set(true, forKey: "tabButtonClosesWindow")
        self?.refresh()
    }
    private lazy var removesTab: SettingsButton = SettingsButton("El botón cerrar saca a la ventana del grupo", kind: .radio) { [weak self] in
        UserDefaults.standard.set(false, forKey: "tabButtonClosesWindow")
        self?.refresh()
    }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 460))
        let actions = SettingsUI.stack([closesWindow, removesTab], spacing: 6)
        actions.edgeInsets = NSEdgeInsets(top: 0, left: 18, bottom: 0, right: 0)
        let rows = [SettingsUI.formRow("Icono de la app:", controls: [icon]), SettingsUI.separator(),
                    SettingsUI.formRow("Badge del Dock:", controls: [badge]), SettingsUI.separator(),
                    SettingsUI.formRow("Cierre de pestañas:", controls: [close, actions])]
        let stack = SettingsUI.stack(rows, spacing: 20)
        SettingsUI.install(stack, in: view, inset: 28)
        SettingsUI.fillWidth(rows, in: stack)
        NotificationCenter.default.addObserver(self, selector: #selector(defaultsChanged),
                                               name: UserDefaults.didChangeNotification, object: nil)
    }

    @objc private func defaultsChanged() { refresh() }

    override func refresh() {
        let defaults = UserDefaults.standard
        icon.state = (defaults.object(forKey: "showTabIcon") as? Bool ?? true) ? .on : .off
        badge.state = (defaults.object(forKey: "showTabBadge") as? Bool ?? true) ? .on : .off
        let showClose = defaults.object(forKey: "showTabCloseButton") as? Bool ?? true
        close.state = showClose ? .on : .off
        let closes = defaults.bool(forKey: "tabButtonClosesWindow")
        closesWindow.state = closes ? .on : .off
        removesTab.state = closes ? .off : .on
        closesWindow.isEnabled = showClose
        removesTab.isEnabled = showClose
    }
}

@MainActor
final class RulesSettingsController: NSViewController {
    private let tabs = NSTabViewController()

    init(store: WorkspaceStore) {
        super.init(nibName: nil, bundle: nil)
        tabs.tabStyle = .unspecified
        tabs.tabView.tabPosition = .top
        tabs.tabView.tabViewBorderType = .bezel
        for (title, controller) in [("Pestañas", TabRulesSettingsController(store: store) as NSViewController),
                                    ("Grupos", GroupingSettingsController(store: store))] {
            let item = NSTabViewItem(viewController: controller)
            item.label = title
            tabs.addTabViewItem(item)
        }
        addChild(tabs)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 460))
        SettingsUI.install(tabs.view, in: view, inset: 20)
        tabs.view.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20).isActive = true
    }
}
