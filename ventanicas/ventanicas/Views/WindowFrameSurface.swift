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

/// Rounded browser tab: a flat base, sloping sides and soft top corners.
struct BrowserTabShape: Shape {
    func path(in rect: CGRect) -> Path {
        let shoulder: CGFloat = min(14, rect.width / 4)
        let radius: CGFloat = 6
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addCurve(to: CGPoint(x: rect.minX + 5, y: rect.maxY - 4),
                      control1: CGPoint(x: rect.minX + 3, y: rect.maxY),
                      control2: CGPoint(x: rect.minX + 4, y: rect.maxY - 1))
        path.addLine(to: CGPoint(x: rect.minX + shoulder - 3, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + shoulder + radius, y: rect.minY),
                          control: CGPoint(x: rect.minX + shoulder - 1, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - shoulder - radius, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - shoulder + 3, y: rect.minY + radius),
                          control: CGPoint(x: rect.maxX - shoulder + 1, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - 5, y: rect.maxY - 4))
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                      control1: CGPoint(x: rect.maxX - 4, y: rect.maxY - 1),
                      control2: CGPoint(x: rect.maxX - 3, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct TabAppearance: ViewModifier {
    let selected: Bool
    let tint: Color?
    var style: VentanicaStyle = .tabs

    func body(content: Content) -> some View {
        if style == .pills {
            content
                .background {
                    Capsule().fill(selected ? AnyShapeStyle(.background.opacity(0.85)) : AnyShapeStyle(.primary.opacity(0.04)))
                        .overlay {
                            if let tint { Capsule().fill(tint.opacity(selected ? 0.24 : 0.12)) }
                        }
                }
                .overlay {
                    Capsule().strokeBorder(tint?.opacity(selected ? 0.65 : 0.25)
                                           ?? .primary.opacity(selected ? 0.12 : 0.04))
                }
                .contentShape(Capsule())
        } else {
            content
                .background {
                    BrowserTabShape()
                        .fill(.regularMaterial)
                        .overlay {
                            BrowserTabShape().fill(selected ? Color(nsColor: .windowBackgroundColor).opacity(0.9)
                                                           : Color.primary.opacity(0.08))
                        }
                        .overlay {
                            if let tint {
                                BrowserTabShape().fill(tint.opacity(selected ? 0.24 : 0.12))
                            }
                        }
                }
                .contentShape(BrowserTabShape())
        }
    }
}
