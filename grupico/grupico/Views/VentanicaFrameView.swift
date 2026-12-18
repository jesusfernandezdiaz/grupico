import SwiftUI

struct VentanicaFrameView: View {
    let group: Ventanica
    let store: WorkspaceStore
    @State private var tabFrames: [CGWindowID: CGRect] = [:]

    var body: some View {
        NativeTabStrip(group: group, windows: group.windows, selectedID: group.selectedID,
                       tint: group.tintColor, store: store, onFramesChanged: { tabFrames = $0 })
            .frame(maxWidth: .infinity)
            .frame(height: WindowGeometry.header)
            .contentShape(Rectangle())
            .overlay {
                HeaderDragRegion(excludedFrames: Array(tabFrames.values),
                                 isTabDragActive: store.draggedTab != nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .ignoresSafeArea()
            .allowsWindowActivationEvents(true)
    }
}

struct VentanicaTabView: View {
    @AppStorage("tabButtonClosesWindow") private var closesWindow = false
    let controls: TabControls
    let member: ManagedWindow
    let selected: Bool
    let tint: NSColor?
    let group: Ventanica
    let store: WorkspaceStore

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: TabStripLayout.iconSpacing) {
                if controls.icon, let icon = member.icon { Image(nsImage: icon).resizable().frame(width: TabStripLayout.iconSize, height: TabStripLayout.iconSize) }
                Text(member.tabName).font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 16).padding(.vertical, 5)
            if controls.closeButton {
                let action = closesWindow ? "Cerrar \(member.tabName)" : "Sacar \(member.tabName) del grupo"
                Button {
                    if closesWindow {
                        if !store.accessibility.requestClose(member) { NSSound.beep() }
                    } else {
                        store.detach(member, from: group)
                    }
                } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                        .frame(width: 21, height: 21).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help(action)
                .accessibilityLabel(action)
            }
        }
        .padding(.trailing, 12).frame(height: 28)
        .modifier(TabAppearance(selected: selected, tint: tint.map { Color(nsColor: $0) }))
        .help(member.label)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(member.tabName)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction { store.selectTab(member, in: group) }
        .accessibilityAction(named: "Renombrar…") { store.rename(member, in: group) }
        .accessibilityAction(named: "Liberar ventana") { store.detach(member, from: group) }
    }
}
