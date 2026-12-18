import CoreGraphics

nonisolated struct TabControls: Equatable {
    let icon: Bool
    let closeButton: Bool
}

nonisolated enum TabStripLayout {
    static let closeSize: CGFloat = 21
    static let trailingInset: CGFloat = 12

    static func hitsCloseButton(_ point: CGPoint, in bounds: CGRect, controls: TabControls) -> Bool {
        guard controls.closeButton else { return false }
        return CGRect(x: bounds.maxX - trailingInset - closeSize, y: bounds.midY - closeSize / 2,
                      width: closeSize, height: closeSize).contains(point)
    }

    static let iconSize: CGFloat = 18
    static let iconSpacing: CGFloat = 7

    static func tabWidth(textWidth: CGFloat, controls: TabControls) -> CGFloat {
        let iconWidth = controls.icon ? iconSize + iconSpacing : 0
        return min(280, max(88, textWidth + 30 + iconWidth + (controls.closeButton ? 27 : 0)))
    }

    // Once a gap is open, cross a neighboring tab's center before moving it.
    // Computing a fresh insertion from compact positions would oscillate when
    // the gap itself pushes a neighboring tab across the mouse position.
    static func insertionIndex(centerX: CGFloat, frames: [CGRect], current: Int?) -> Int {
        guard let current else { return frames.firstIndex { centerX < $0.midX } ?? frames.count }
        var index = min(max(0, current), frames.count)
        while index > 0, centerX < frames[index - 1].midX { index -= 1 }
        while index < frames.count, centerX > frames[index].midX { index += 1 }
        return index
    }

    static func frames(widths: [CGFloat], gapIndex: Int?, gapWidth: CGFloat,
                       height: CGFloat = 28, spacing: CGFloat = -10, leadingInset: CGFloat = 0) -> (tabs: [CGRect], gap: CGRect?, width: CGFloat) {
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
