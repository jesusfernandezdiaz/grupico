import SwiftUI

struct WindowFrameSurface: View {
    let tint: Color?

    var body: some View {
        Group {
            if #available(macOS 26.0, *) {
                Color.clear
            } else {
                Capsule(style: .circular)
                    .fill(.regularMaterial)
                    .overlay {
                        if let tint {
                            Capsule(style: .circular).fill(tint.opacity(0.18))
                        }
                    }
            }
        }
        .allowsHitTesting(false)
    }
}

struct TabAppearance: ViewModifier {
    let selected: Bool
    let tint: Color?

    func body(content: Content) -> some View {
        content
            .background {
                Capsule(style: .circular)
                    .fill(selected ? AnyShapeStyle(.background.opacity(0.85)) : AnyShapeStyle(.primary.opacity(0.04)))
                    .overlay {
                        if let tint {
                            Capsule(style: .circular).fill(tint.opacity(selected ? 0.24 : 0.12))
                        }
                    }
            }
            .overlay {
                Capsule(style: .circular)
                    .strokeBorder(tint?.opacity(selected ? 0.65 : 0.25)
                                  ?? .primary.opacity(selected ? 0.12 : 0.04))
            }
    }
}

