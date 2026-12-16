import SwiftUI

struct VentanicaFrameView: View {
    let group: Ventanica
    let store: WorkspaceStore
    @State private var tabFrames: [CGWindowID: CGRect] = [:]

    var body: some View {
        HStack(spacing: 4) {
            NativeTabStrip(group: group, windows: group.windows, selectedID: group.selectedID,
                           tint: group.tintColor, store: store, onFramesChanged: { tabFrames = $0 })
                .frame(maxWidth: .infinity)
                .frame(height: 28)
            HeaderOptionsButton(group: group, store: store)
                .frame(width: 28, height: 28)
        }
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
    let member: ManagedWindow
    let selected: Bool
    let tint: NSColor?
    let group: Ventanica
    let store: WorkspaceStore

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 7) {
                if let icon = member.icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                Text(member.tabName).font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 16).padding(.vertical, 5)
            Button { store.detach(member, from: group) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).padding(6)
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .help("Liberar \(member.tabName) sin cerrar su ventana")
            .accessibilityLabel("Liberar \(member.tabName)")
        }
        .padding(.trailing, 12).frame(height: 28)
        .modifier(TabAppearance(selected: selected, tint: tint.map { Color(nsColor: $0) }))
        .help(member.label)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(member.tabName)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction { store.selectTab(member, in: group) }
        .contextMenu {
            Text(member.label)
            Button("Renombrar…") { store.rename(member, in: group) }
            Divider()
            Button("Liberar ventana") { store.detach(member, from: group) }
        }
    }
}
