import CoreGraphics

nonisolated struct TabControls: Equatable {
    let icon: Bool
    let closeButton: Bool
    let badge: Bool

    init(icon: Bool, closeButton: Bool, badge: Bool = true) {
        self.icon = icon
        self.closeButton = closeButton
        self.badge = badge
    }
}

nonisolated enum TabStripLayout {
    static let closeSize: CGFloat = 21
    static let closeSpacing: CGFloat = 2
    static let leadingInset: CGFloat = 16
    static let minimumWidth = leadingInset + iconSize + trailingInset
    static let spacing: CGFloat = -10

    static func showsCloseButton(width: CGFloat, controls: TabControls) -> Bool {
        controls.closeButton && width >= (controls.icon ? 88 : 70)
    }

    static let trailingInset: CGFloat = 12

    static func hitsCloseButton(_ point: CGPoint, in bounds: CGRect, controls: TabControls) -> Bool {
        guard showsCloseButton(width: bounds.width, controls: controls) else { return false }
        return CGRect(x: bounds.maxX - trailingInset - closeSize, y: bounds.midY - closeSize / 2,
                      width: closeSize, height: closeSize).contains(point)
    }

    static let iconSize: CGFloat = 18
    static let iconSpacing: CGFloat = 7
    static let badgeHeight: CGFloat = 16

    static func badgeWidth(for label: String, tabWidth: CGFloat = 280) -> CGFloat {
        let digit = label.count == 1 ? label.first?.wholeNumberValue : nil
        let circular = digit.map { (0...9).contains($0) } ?? false
        let width: CGFloat = circular ? badgeHeight : 23
        return min(width, max(badgeHeight, tabWidth - leadingInset - trailingInset))
    }

    static func badgeSpacing(tabWidth: CGFloat) -> CGFloat { tabWidth >= 88 ? 6 : 0 }

    static func badgeInset(for label: String?, tabWidth: CGFloat = 280) -> CGFloat {
        label.map { badgeWidth(for: $0, tabWidth: tabWidth) + badgeSpacing(tabWidth: tabWidth) } ?? 0
    }

    static func tabWidth(textWidth: CGFloat, controls: TabControls, badge: String? = nil) -> CGFloat {
        let iconWidth = controls.icon ? iconSize + iconSpacing : 0
        return min(280, max(88, textWidth + 30 + iconWidth + badgeInset(for: controls.badge ? badge : nil)
                            + (controls.closeButton ? closeSize + closeSpacing : 0)))
    }

    // Ease into pointer tracking only during pickup, then follow it exactly.
    static func pickupProgress(elapsed: Double) -> CGFloat {
        let t = min(1, max(0, elapsed / 0.20))
        return t * t * (3 - 2 * t)
    }

    static func draggedFrame(_ tab: CGRect, translationX: CGFloat, in group: CGRect) -> CGRect {
        let width = min(tab.width, group.width)
        let margin = min(WindowGeometry.tabOffset, (group.width - width) / 2)
        let x = min(max(group.minX + margin, tab.minX + translationX), group.maxX - margin - width)
        return CGRect(x: x, y: tab.minY, width: width, height: tab.height)
    }

    // After a swap the neighbor slides underneath the dragged tab. Require
    // deliberate travel back from the furthest pointer position to swap back.
    nonisolated struct DragOrder {
        private var previous: CGFloat
        private var reversalAnchor: CGFloat?
        private var swappedRight = false

        init(pointerX: CGFloat) { previous = pointerX }

        mutating func index(pointerX: CGFloat, dragged: CGRect, frames: [CGRect], current: Int) -> Int {
            let start = min(max(0, current), frames.count)
            guard pointerX != previous else { return start }
            let right = pointerX > previous
            previous = pointerX
            if let anchor = reversalAnchor {
                if right == swappedRight {
                    reversalAnchor = right ? max(anchor, pointerX) : min(anchor, pointerX)
                } else {
                    let travel = right ? pointerX - anchor : anchor - pointerX
                    guard travel >= 8 else { return start }
                    reversalAnchor = nil
                }
            }

            var index = start
            if right {
                while index < frames.count {
                    let neighbor = frames[index]
                    guard dragged.maxX >= neighbor.minX + neighbor.width * 0.25
                            || (index == frames.count - 1 && pointerX >= neighbor.midX) else { break }
                    index += 1
                }
            } else {
                while index > 0 {
                    let neighbor = frames[index - 1]
                    guard dragged.minX <= neighbor.maxX - neighbor.width * 0.25
                            || (index == 1 && pointerX <= neighbor.midX) else { break }
                    index -= 1
                }
            }
            if index != start {
                reversalAnchor = pointerX
                swappedRight = right
            }
            return index
        }
    }

    // A transfer from another group has no local preview. Use the pointer.
    // Computing a fresh insertion from compact positions would oscillate when
    // the gap itself pushes a neighboring tab across the mouse position.
    static func insertionIndex(pointerX: CGFloat, frames: [CGRect], current: Int?) -> Int {
        guard let current else { return frames.firstIndex { pointerX < $0.midX } ?? frames.count }
        var index = min(max(0, current), frames.count)
        while index > 0, pointerX < frames[index - 1].midX { index -= 1 }
        while index < frames.count, pointerX > frames[index].midX { index += 1 }
        return index
    }

    // Find a common width cap. Narrower tabs keep their preferred width
    // until the widest tabs have shrunk to match them.
    static func fittedWidths(_ widths: [CGFloat], available: CGFloat) -> [CGFloat] {
        guard !widths.isEmpty else { return [] }
        var budget = available - spacing * CGFloat(widths.count - 1)
        guard budget < widths.reduce(0, +) else { return widths }
        for (index, width) in widths.sorted().enumerated() {
            let cap = max(minimumWidth, budget / CGFloat(widths.count - index))
            if width >= cap { return widths.map { min($0, cap) } }
            budget -= width
        }
        return widths
    }

    static func frames(widths: [CGFloat], gapIndex: Int?, gapWidth: CGFloat,
                       height: CGFloat = 28, spacing: CGFloat = TabStripLayout.spacing, leadingInset: CGFloat = 0) -> (tabs: [CGRect], gap: CGRect?, width: CGFloat) {
        var x = leadingInset
        var result: [CGRect] = []
        var gap: CGRect?
        for index in 0...widths.count {
            if index == gapIndex {
                gap = CGRect(x: x, y: 0, width: gapWidth, height: height)
                x += gapWidth + spacing
            }
            if index < widths.count {
                result.append(CGRect(x: x, y: 0, width: widths[index], height: height))
                x += widths[index] + spacing
            }
        }
        return (result, gap, max(result.last?.maxX ?? 0, gap?.maxX ?? 0))
    }
}
