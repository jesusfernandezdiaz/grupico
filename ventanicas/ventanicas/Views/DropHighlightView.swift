import SwiftUI

struct DropHighlightView: View {
    let adding: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(.tint.opacity(0.10))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.tint, lineWidth: 3) }
            .overlay(alignment: .top) {
                Label(adding ? "Suelta para añadir una pestaña" : "Suelta para crear una ventanica", systemImage: "plus.rectangle.on.rectangle")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 12)
            }
            .padding(2)
    }
}
