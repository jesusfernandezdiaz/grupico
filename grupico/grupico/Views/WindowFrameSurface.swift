import SwiftUI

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
    let tint: NSColor?
    let colorScheme: ColorScheme

    var contrastingForeground: Color? {
        guard selected, let color = tint?.usingColorSpace(.sRGB) else { return nil }
        var environment = EnvironmentValues()
        environment.colorScheme = colorScheme
        let background = Color(nsColor: .windowBackgroundColor).resolve(in: environment)
        let alpha = color.alphaComponent
        // Contrast follows the tint composited over the neutral tab background.
        let components = zip(
            [color.redComponent, color.greenComponent, color.blueComponent],
            [CGFloat(background.red), CGFloat(background.green), CGFloat(background.blue)]
        ).map { foreground, background in
            let component = foreground * alpha + background * (1 - alpha)
            return component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * components[0] + 0.7152 * components[1] + 0.0722 * components[2]
        let blackContrast = (luminance + 0.05) / 0.05
        let whiteContrast = 1.05 / (luminance + 0.05)
        return whiteContrast > blackContrast ? .white : .black
    }

    func body(content: Content) -> some View {
        content
            .foregroundStyle(contrastingForeground ?? .primary)
            .background {
                BrowserTabShape()
                    .fill(.regularMaterial)
                    .overlay {
                        BrowserTabShape().fill(selected || tint != nil
                            ? Color(nsColor: .windowBackgroundColor).opacity(0.9)
                            : Color.primary.opacity(0.08))
                    }
                    .overlay {
                        if let tint {
                            BrowserTabShape().fill(Color(nsColor: tint).opacity(selected ? 1 : 1.0 / 3.0))
                        }
                    }
            }
            .contentShape(BrowserTabShape())
    }
}
