import AppKit
import SwiftUI

struct WorkspaceBadge: View {
    let name: String
    let width: CGFloat
    let foreground: Color

    static let spacing: CGFloat = 6
    private static let fontSize: CGFloat = 10
    private static let horizontalPadding: CGFloat = 6

    static func preferredWidth(for name: String) -> CGFloat {
        let textWidth = (name as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        ]).width
        return min(112, ceil(textWidth) + horizontalPadding * 2)
    }

    var body: some View {
        Text(name)
            .font(.system(size: Self.fontSize, weight: .semibold))
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, Self.horizontalPadding)
            .frame(width: width, height: 16)
            .foregroundStyle(foreground.opacity(0.65))
            .background(foreground.opacity(0.10), in: Capsule())
            .overlay { Capsule().strokeBorder(foreground.opacity(0.20), lineWidth: 0.5) }
            .help("Espacio de trabajo: \(name)")
            .accessibilityHidden(true)
    }
}
