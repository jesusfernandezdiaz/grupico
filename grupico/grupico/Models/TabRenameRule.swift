import AppKit

struct RuleColor: Codable, Equatable {
    let red, green, blue, alpha: CGFloat

    init?(_ color: NSColor) {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        red = rgb.redComponent
        green = rgb.greenComponent
        blue = rgb.blueComponent
        alpha = rgb.alphaComponent
    }

    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
}

struct TabRenameRule: Identifiable, Codable {
    var id = UUID()
    var keyword = ""
    var replacement = ""

    var color: RuleColor?

    struct Match: Equatable {
        let name: String?
        let color: RuleColor?
    }

    static func match(_ title: String, rules: [Self]) -> Match? {
        for rule in rules {
            let key = rule.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = rule.replacement.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !name.isEmpty || rule.color != nil else { continue }
            if title.localizedCaseInsensitiveContains(key) {
                return Match(name: name.isEmpty ? nil : name, color: rule.color)
            }
        }
        return nil
    }
}
