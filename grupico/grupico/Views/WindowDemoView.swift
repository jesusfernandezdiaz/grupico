import SwiftUI

struct WindowDemoView: View {
    var body: some View {
        VStack(spacing: WindowGeometry.headerGap) {
            HStack(spacing: -10) {
                demoTab("Safari", icon: "safari", selected: true).zIndex(1)
                demoTab("Notas", icon: "note.text", selected: false)
                demoTab("Finder", icon: "folder", selected: false)
                Spacer()
                Text("⌃").font(.title3).foregroundStyle(.secondary)
            }.padding(.horizontal, 24)
            VStack(spacing: 14) {
                Image(systemName: "rectangle.on.rectangle.angled")
                    .font(.system(size: 32, weight: .light)).foregroundStyle(.tint)
                Text("Un lugar para lo que estás haciendo.").font(.system(size: 16, weight: .medium, design: .rounded))
                HStack(spacing: 6) {
                    Text("control").font(.system(size: 11, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 9).padding(.vertical, 5).background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                    Text("+ arrastrar una ventana").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 142)
            .background(.background, in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ejemplo de un grupo con pestañas de Safari, Notas y Finder")
    }

    private func demoTab(_ name: String, icon: String, selected: Bool) -> some View {
        Label(name, systemImage: icon).font(.system(size: 12, weight: selected ? .semibold : .regular))
            .padding(.horizontal, 16).frame(height: WindowGeometry.header)
            .modifier(TabAppearance(selected: selected, tint: nil))
            .foregroundStyle(selected ? .primary : .secondary)
    }
}
