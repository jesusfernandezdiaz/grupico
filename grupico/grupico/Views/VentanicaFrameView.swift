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
        .accessibilityAction(named: "Renombrar…") { store.rename(member, in: group) }
        .accessibilityAction(named: "Liberar ventana") { store.detach(member, from: group) }
    }

    private func content(width: CGFloat) -> some View {
        let icon = controls.icon ? member.icon : nil
        return HStack(spacing: 6) {
            HStack(spacing: TabStripLayout.iconSpacing) {
                if let icon {
                    Image(nsImage: icon).resizable().frame(width: TabStripLayout.iconSize, height: TabStripLayout.iconSize)
                }
                if icon == nil || width >= TabStripLayout.minimumWidth + TabStripLayout.iconSpacing + 12 {
                    title(width: width, showsIcon: icon != nil)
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

    private func title(width: CGFloat, showsIcon: Bool) -> some View {
        let iconWidth = showsIcon ? TabStripLayout.iconSize + TabStripLayout.iconSpacing : 0
        let closeWidth = TabStripLayout.showsCloseButton(width: width, controls: controls) ? TabStripLayout.closeSize + 6 : 0
        let available = width - TabStripLayout.leadingInset - TabStripLayout.trailingInset - iconWidth - closeWidth
        let badgeWidth = workspaceName.map {
            min(WorkspaceBadge.preferredWidth(for: $0), max(0, available - 24 - WorkspaceBadge.spacing))
        } ?? 0
        return HStack(spacing: WorkspaceBadge.spacing) {
            Text(member.tabName)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.tail)
            if let workspaceName, badgeWidth >= 18 {
                WorkspaceBadge(name: workspaceName, width: badgeWidth,
                               foreground: appearance.contrastingForeground ?? .primary)
                    .layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
