import CoreGraphics

@main
enum TabStripLayoutChecks {
    static func main() {
        let widths: [CGFloat] = [100, 160, 80]
        let compact = TabStripLayout.frames(widths: widths, gapIndex: nil, gapWidth: 120)
        precondition(compact.tabs.map(\.minX) == [24, 114, 264])
        precondition(compact.width == 360 && compact.gap == nil)

        // Opening a gap must preserve every tab's own width and the shared overlap,
        // including a dragged tab wider than any of its neighbors.
        for gapWidth: CGFloat in [88, 120, 280] {
            for index in 0...widths.count {
                let plan = TabStripLayout.frames(widths: widths, gapIndex: index, gapWidth: gapWidth)
                precondition(plan.tabs.map(\.width) == widths)
                precondition(plan.gap?.width == gapWidth)
                var occupied = plan.tabs
                occupied.insert(plan.gap!, at: index)
                for pair in zip(occupied, occupied.dropFirst()) {
                    precondition(pair.1.minX - pair.0.maxX == -10)
                }
                // A stationary pointer in the open slot must never toggle the
                // gap back and forth as its neighbors move out of the way.
                precondition(TabStripLayout.insertionIndex(centerX: plan.gap!.midX,
                                                           frames: plan.tabs, current: index) == index)
            }
        }

        let pills = TabStripLayout.frames(widths: widths, gapIndex: nil, gapWidth: 0, spacing: 5, leadingInset: 0)
        precondition(pills.tabs.map(\.minX) == [0, 105, 270])
        precondition(pills.width == 366)

        let open = TabStripLayout.frames(widths: widths, gapIndex: 2, gapWidth: 120)
        precondition(TabStripLayout.insertionIndex(centerX: 330, frames: open.tabs, current: 2) == 2)
        let left = TabStripLayout.insertionIndex(centerX: 170, frames: open.tabs, current: 2)
        precondition(left == 1)
        let shifted = TabStripLayout.frames(widths: widths, gapIndex: left, gapWidth: 120)
        precondition(TabStripLayout.insertionIndex(centerX: 170, frames: shifted.tabs, current: left) == left)
        precondition(TabStripLayout.insertionIndex(centerX: -100, frames: open.tabs, current: 2) == 0)
        precondition(TabStripLayout.insertionIndex(centerX: 1000, frames: open.tabs, current: 2) == widths.count)
        precondition(TabStripLayout.insertionIndex(centerX: 20, frames: [], current: nil) == 0)
        let empty = TabStripLayout.frames(widths: [], gapIndex: 0, gapWidth: 120)
        precondition(empty.tabs.isEmpty && empty.gap?.width == 120)
        print("Tab strip checks passed: widths, gaps, boundary crossing and stable variable-width insertion.")
    }
}
