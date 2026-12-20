import SwiftUI

struct VentanicaFrameView: View {
    let group: Ventanica
    let store: WorkspaceStore

    var body: some View {
        NativeTabStrip(group: group, windows: group.windows, selectedID: group.selectedID,
                       tint: group.tintColor, workspaces: store.workspaces, store: store)
            .frame(maxWidth: .infinity)
            .frame(height: WindowGeometry.header)
            .contentShape(Rectangle())
            .ignoresSafeArea()
            .allowsWindowActivationEvents(true)
    }
}

struct VentanicaTabView: View {
    @AppStorage("tabButtonClosesWindow") private var closesWindow = false
    @Environment(\.colorScheme) private var colorScheme
    let controls: TabControls
    let member: ManagedWindow
    let selected: Bool
    let tint: NSColor?
    let workspaceName: String?
    let group: Ventanica
    let store: WorkspaceStore
    var isEditing = false
    var onRename: () -> Void = {}

    private var appearance: TabAppearance {
        TabAppearance(selected: selected, tint: tint, colorScheme: colorScheme)
    }

    var body: some View {
        GeometryReader { geometry in
            content(width: geometry.size.width)
        }
        .frame(height: 28)
        .modifier(appearance)
        .help(workspaceName.map { "\(member.label)\nEspacio de trabajo: \($0)" } ?? member.label)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(workspaceName.map { "\(member.tabName), espacio de trabajo: \($0)" } ?? member.tabName)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction { store.selectTab(member, in: group) }
        .accessibilityAction(named: "Renombrar…", onRename)
        .accessibilityAction(named: "Liberar ventana") { store.detach(member, from: group) }
    }

    private func content(width: CGFloat) -> some View {
        let icon = controls.icon && (!isEditing || width >= 88) ? member.icon : nil
        return HStack(spacing: TabStripLayout.closeSpacing) {
            HStack(spacing: TabStripLayout.iconSpacing) {
                if let icon {
                    Image(nsImage: icon).resizable().frame(width: TabStripLayout.iconSize, height: TabStripLayout.iconSize)
                }
                if icon == nil || width >= TabStripLayout.minimumWidth + TabStripLayout.iconSpacing + 12 {
                    titleText
                        .opacity(isEditing ? 0 : 1)
                        .accessibilityHidden(isEditing)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, TabStripLayout.leadingInset).padding(.vertical, 5)
            if TabStripLayout.showsCloseButton(width: width, controls: controls) {
                let action = closesWindow ? "Cerrar \(member.tabName)" : "Sacar \(member.tabName) del grupo"
                Button {
                    let panel = store.controller(for: group.id)?.window as? VentanicaPanel
                    panel?.suppressActivationForMouseSequence()
                    if closesWindow {
                        if !store.accessibility.requestClose(member) { NSSound.beep() }
                    } else {
                        store.detach(member, from: group)
                    }
                } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                        .frame(width: TabStripLayout.closeSize, height: TabStripLayout.closeSize).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(appearance.contrastingForeground ?? Color(nsColor: .secondaryLabelColor))
                .help(action)
                .accessibilityLabel(action)
            }
        }
        .padding(.trailing, TabStripLayout.trailingInset).frame(height: 28)
    }

    private var titleText: Text {
        guard let workspaceName else { return Text(member.tabName) }
        let suffix = Text("    \(workspaceName)")
            .foregroundColor((appearance.contrastingForeground ?? .primary).opacity(0.50))
        return Text("\(Text(member.tabName))\(suffix)")
    }
}
