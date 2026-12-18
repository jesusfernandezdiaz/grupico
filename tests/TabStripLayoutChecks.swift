import CoreGraphics

@main
enum TabStripLayoutChecks {
    static func main() {
        let withIcon = TabStripLayout.tabWidth(textWidth: 100, controls: TabControls(icon: true, closeButton: true))
        let withoutIcon = TabStripLayout.tabWidth(textWidth: 100, controls: TabControls(icon: false, closeButton: true))
        precondition(withIcon == 182 && withoutIcon == 157)
        precondition(TabStripLayout.tabWidth(textWidth: 5, controls: TabControls(icon: false, closeButton: true)) == 88)
        precondition(TabStripLayout.tabWidth(textWidth: 300, controls: TabControls(icon: false, closeButton: true)) == 280)

        precondition(TabStripLayout.tabWidth(textWidth: 100, controls: TabControls(icon: true, closeButton: false)) == 155)
        precondition(TabStripLayout.tabWidth(textWidth: 100, controls: TabControls(icon: false, closeButton: false)) == 130)

        for width: CGFloat in [88, 182, 280] {
            let bounds = CGRect(x: 0, y: 0, width: width, height: 28)
            for visible in [true, false] {
                let controls = TabControls(icon: true, closeButton: visible)
                func hitsClose(_ x: CGFloat, _ y: CGFloat) -> Bool {
                    TabStripLayout.hitsCloseButton(CGPoint(x: x, y: y), in: bounds, controls: controls)
                }
                precondition(hitsClose(width - 22, 14) == visible)
                precondition(!hitsClose(width / 2, 14) && !hitsClose(width - 37, 14))
                precondition(!hitsClose(width - 22, 2) && !hitsClose(width - 10, 14))
            }
        }

        let widths: [CGFloat] = [100, 160, 80]
        let compact = TabStripLayout.frames(widths: widths, gapIndex: nil, gapWidth: 120)
        precondition(compact.tabs.map(\.minX) == [0, 90, 240])
        precondition(compact.width == 320 && compact.gap == nil)

        // Opening a gap must preserve every tab's own width and the shared overlap,
        // including a dragged tab wider than any of its neighbors.
        for gapWidth: CGFloat in [88, 120, 280] {
            for index in 0...widths.count {
                let plan = TabStripLayout.frames(widths: widths, gapIndex: index, gapWidth: gapWidth)
                precondition(plan.tabs.map(\.width) == widths)
                precondition(plan.gap?.width == gapWidth)
                var occupied = plan.tabs
                occupied.insert(plan.gap!, at: index)
                precondition(plan.width == occupied.last!.maxX)
                for pair in zip(occupied, occupied.dropFirst()) {
                    precondition(pair.1.minX - pair.0.maxX == -10)
                }
                // A stationary pointer in the open slot must never toggle the
                // gap back and forth as its neighbors move out of the way.
                precondition(TabStripLayout.insertionIndex(centerX: plan.gap!.midX,
                                                           frames: plan.tabs, current: index) == index)
            }
        }


        let open = TabStripLayout.frames(widths: widths, gapIndex: 2, gapWidth: 120)
        precondition(TabStripLayout.insertionIndex(centerX: 306, frames: open.tabs, current: 2) == 2)
        let left = TabStripLayout.insertionIndex(centerX: 146, frames: open.tabs, current: 2)
        precondition(left == 1)
        let shifted = TabStripLayout.frames(widths: widths, gapIndex: left, gapWidth: 120)
        precondition(TabStripLayout.insertionIndex(centerX: 146, frames: shifted.tabs, current: left) == left)
        precondition(TabStripLayout.insertionIndex(centerX: -100, frames: open.tabs, current: 2) == 0)
        precondition(TabStripLayout.insertionIndex(centerX: 1000, frames: open.tabs, current: 2) == widths.count)
        precondition(TabStripLayout.insertionIndex(centerX: 20, frames: [], current: nil) == 0)
        let empty = TabStripLayout.frames(widths: [], gapIndex: 0, gapWidth: 120)
        precondition(empty.tabs.isEmpty && empty.gap?.width == 120)
        print("Tab strip checks passed: widths, gaps, boundary crossing and stable variable-width insertion.")
    }
}
