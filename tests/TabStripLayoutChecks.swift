import CoreGraphics

@main
enum TabStripLayoutChecks {
    static func main() {
        let preferred: [CGFloat] = [100, 200, 250]
        precondition(TabStripLayout.fittedWidths(preferred, available: 600) == preferred)
        precondition(TabStripLayout.fittedWidths(preferred, available: 510) == [100, 200, 230])
        precondition(TabStripLayout.fittedWidths(preferred, available: 480) == [100, 200, 200])
        precondition(TabStripLayout.fittedWidths(preferred, available: 380) == [100, 150, 150])
        precondition(TabStripLayout.fittedWidths([250, 100, 200], available: 380) == [150, 100, 150])
        precondition(TabStripLayout.fittedWidths(preferred, available: 250) == [90, 90, 90])
        precondition(TabStripLayout.fittedWidths(preferred, available: 100) == [46, 46, 46])
        precondition(TabStripLayout.fittedWidths([], available: 0).isEmpty)
        let compactControls = TabControls(icon: true, closeButton: true)
        precondition(!TabStripLayout.hitsCloseButton(CGPoint(x: 24, y: 14),
            in: CGRect(x: 0, y: 0, width: 46, height: 28), controls: compactControls))
        for available in 1...600 {
            let fitted = TabStripLayout.fittedWidths(preferred, available: CGFloat(available))
            let plan = TabStripLayout.frames(widths: fitted, gapIndex: nil, gapWidth: 0)
            precondition(abs(plan.width - CGFloat(min(530, max(118, available)))) < 0.001)
            for i in fitted.indices {
                var peers = fitted
                let gap = peers.remove(at: i)
                let drag = TabStripLayout.frames(widths: peers, gapIndex: i, gapWidth: gap)
                precondition(drag.gap == plan.tabs[i] && drag.width == plan.width)
            }
        }

        let withIcon = TabStripLayout.tabWidth(textWidth: 100, controls: TabControls(icon: true, closeButton: true))
        let withoutIcon = TabStripLayout.tabWidth(textWidth: 100, controls: TabControls(icon: false, closeButton: true))
        precondition(withIcon == 178 && withoutIcon == 153)
        precondition(TabStripLayout.tabWidth(textWidth: 5, controls: TabControls(icon: false, closeButton: true)) == 88)
        precondition(TabStripLayout.tabWidth(textWidth: 300, controls: TabControls(icon: false, closeButton: true)) == 280)

        precondition(TabStripLayout.tabWidth(textWidth: 100, controls: TabControls(icon: true, closeButton: false)) == 155)
        precondition(TabStripLayout.tabWidth(textWidth: 100, controls: TabControls(icon: false, closeButton: false)) == 130)

        for width: CGFloat in [88, 178, 280] {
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

        precondition(TabStripLayout.pickupProgress(elapsed: 0) == 0)
        precondition(TabStripLayout.pickupProgress(elapsed: 0.10) == 0.5)
        precondition(TabStripLayout.pickupProgress(elapsed: 0.20) == 1)
        precondition(TabStripLayout.pickupProgress(elapsed: 2) == 1)

        let group = CGRect(x: -950, y: 120, width: 600, height: 480)
        let tab = CGRect(x: -800, y: 572, width: 160, height: 28)
        for (dx, expectedX) in [(-900, -926), (0, -800), (47, -753), (900, -534)] {
            let dragged = TabStripLayout.draggedFrame(tab, translationX: CGFloat(dx), in: group)
            precondition(dragged == CGRect(x: CGFloat(expectedX), y: tab.minY, width: tab.width, height: tab.height))
        }
        let tight = CGRect(x: 10, y: 0, width: 180, height: 600)
        let centered = TabStripLayout.draggedFrame(tab, translationX: 2000, in: tight)
        precondition(centered.midX == tight.midX && centered.width == tab.width)
        let narrow = CGRect(x: 10, y: 0, width: 130, height: 600)
        let clipped = TabStripLayout.draggedFrame(tab, translationX: 2000, in: narrow)
        precondition(clipped.minX == narrow.minX && clipped.maxX == narrow.maxX)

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
                precondition(TabStripLayout.insertionIndex(pointerX: plan.gap!.midX,
                                                           frames: plan.tabs, current: index) == index)
            }
        }


        // A wide preview cannot center over a narrow edge tab, but the
        // pointer can reach either end independently of the grab offset.
        let wide = TabStripLayout.frames(widths: [88, 88], gapIndex: 1, gapWidth: 280)
        precondition(TabStripLayout.insertionIndex(pointerX: 10, frames: wide.tabs, current: 1) == 0)
        precondition(TabStripLayout.insertionIndex(pointerX: wide.width - 10, frames: wide.tabs, current: 1) == 2)

        let open = TabStripLayout.frames(widths: widths, gapIndex: 2, gapWidth: 120)
        precondition(TabStripLayout.insertionIndex(pointerX: 306, frames: open.tabs, current: 2) == 2)
        let left = TabStripLayout.insertionIndex(pointerX: 146, frames: open.tabs, current: 2)
        precondition(left == 1)
        let shifted = TabStripLayout.frames(widths: widths, gapIndex: left, gapWidth: 120)
        precondition(TabStripLayout.insertionIndex(pointerX: 146, frames: shifted.tabs, current: left) == left)
        precondition(TabStripLayout.insertionIndex(pointerX: -100, frames: open.tabs, current: 2) == 0)
        precondition(TabStripLayout.insertionIndex(pointerX: 1000, frames: open.tabs, current: 2) == widths.count)
        precondition(TabStripLayout.insertionIndex(pointerX: 20, frames: [], current: nil) == 0)
        // The resting overlap is 10 pt. A 160 pt neighbor moves at 40 pt.
        let first = TabStripLayout.frames(widths: [160], gapIndex: 0, gapWidth: 100)
        let last = TabStripLayout.frames(widths: [160], gapIndex: 1, gapWidth: 100)
        var order = TabStripLayout.DragOrder(pointerX: 50)
        func move(_ dx: CGFloat, from index: Int) -> Int {
            order.index(pointerX: 50 + dx, dragged: first.gap!.offsetBy(dx: dx, dy: 0),
                        frames: index == 0 ? first.tabs : last.tabs, current: index)
        }
        precondition(move(29, from: 0) == 0)
        precondition(move(30, from: 0) == 1)
        precondition(move(30, from: 1) == 1)
        precondition(move(26, from: 1) == 1)
        precondition(move(22, from: 1) == 0)
        order = TabStripLayout.DragOrder(pointerX: 200)
        precondition(move(121, from: 1) == 1)
        precondition(move(120, from: 1) == 0)

        // Pointer reaches an edge even if the constrained preview cannot.
        var edge = TabStripLayout.DragOrder(pointerX: 200)
        precondition(edge.index(pointerX: 5, dragged: wide.gap!, frames: wide.tabs, current: 1) == 0)
        edge = TabStripLayout.DragOrder(pointerX: 200)
        precondition(edge.index(pointerX: wide.width, dragged: wide.gap!, frames: wide.tabs, current: 1) == 2)
        var fast = TabStripLayout.DragOrder(pointerX: 0)
        precondition(fast.index(pointerX: 400, dragged: tab.offsetBy(dx: 1200, dy: 0),
                                frames: compact.tabs, current: 0) == widths.count)
        let empty = TabStripLayout.frames(widths: [], gapIndex: 0, gapWidth: 120)
        precondition(empty.tabs.isEmpty && empty.gap?.width == 120)
        print("Tab strip checks passed: widths, gaps, boundary crossing and stable variable-width insertion.")
    }
}
