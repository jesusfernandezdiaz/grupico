import Foundation
import CoreGraphics

@main
enum WindowGeometryChecks {
    static func main() {
        precondition(WindowGeometry.tabOrder(frontToBack: [2, 1], createdInOrder: [2]) == [1, 2])
        precondition(WindowGeometry.tabOrder(frontToBack: [3, 2, 1], createdInOrder: [2, 3]) == [1, 2, 3])
        precondition(WindowGeometry.tabOrder(frontToBack: [3, 2], createdInOrder: [2, 3]) == [2, 3])
        precondition(WindowGeometry.tabOrder(frontToBack: [3, 2], createdInOrder: []) == [3, 2])

        precondition(WindowGeometry.tabOrder(frontToBack: [4, 2, 1], createdInOrder: [4, 4, 5]) == [2, 1, 4])

        let content = CGRect(x: -1050, y: 120, width: 900, height: 600)
        for width: CGFloat in [108, 310, 1500] {
            let panel = WindowGeometry.tabPanel(above: content, stripWidth: width)
            precondition(panel.minX == content.minX + 24)
            precondition(panel.maxX == min(content.maxX - 24, panel.minX + width))
            precondition(!panel.contains(CGPoint(x: panel.maxX + 1, y: panel.midY)))
            precondition(WindowGeometry.contentFrame(belowTabPanel: panel, size: content.size) == content)
        }

        let displayHeight: CGFloat = 1080
        let cases: [(CGRect, CGRect)] = [
            (CGRect(x: 100, y: 80, width: 800, height: 600), CGRect(x: 100, y: 400, width: 800, height: 600)),
            // Display to the left, with a window extending below the main display.
            (CGRect(x: -1600, y: 700, width: 1000, height: 700), CGRect(x: -1600, y: -320, width: 1000, height: 700)),
            // Display above the main one: AX y must be negative.
            (CGRect(x: 200, y: -900, width: 900, height: 700), CGRect(x: 200, y: 1280, width: 900, height: 700))
        ]
        for (ax, appKit) in cases {
            precondition(WindowGeometry.flip(ax, mainScreenHeight: displayHeight) == appKit)
            precondition(WindowGeometry.flip(appKit, mainScreenHeight: displayHeight) == ax)
            let groupFrame = WindowGeometry.enclosing(appKit)
            precondition(WindowGeometry.content(in: groupFrame) == appKit)
            precondition(groupFrame.maxY - appKit.maxY == WindowGeometry.header, "Reserve the header and its gap")
            precondition(groupFrame.minX == appKit.minX && groupFrame.minY == appKit.minY)
            precondition(groupFrame.width == appKit.width, "There must be no side borders")
            let header = WindowGeometry.headerFrame(above: appKit)
            precondition(header.height == 28 && header.minY == appKit.maxY)
            precondition(header.minX == appKit.minX && header.width == appKit.width)
            precondition(WindowGeometry.contentFrame(below: header, height: appKit.height) == appKit,
                         "Header movement must preserve the actual window height")
            let overlap = header.intersection(appKit)
            precondition(overlap.isNull || overlap.height == 0, "The header must never cover app content")
        }

        // Both styles must round-trip the same app frame and remain on screen.
        let appFrame = CGRect(x: 100, y: 200, width: 800, height: 500)
        let usable = CGRect(x: 0, y: 0, width: 1200, height: 900)
        let whole = WindowGeometry.enclosing(appFrame)
        precondition(WindowGeometry.content(in: whole) == appFrame)
        let tabHeader = WindowGeometry.headerFrame(above: appFrame)
        precondition(tabHeader.height == 28)
        precondition(tabHeader.minY - appFrame.maxY == 0)
        precondition(WindowGeometry.contentFrame(below: tabHeader, height: appFrame.height) == appFrame)
        let fittedContent = WindowGeometry.fittingContent(usable, to: usable)
        precondition(WindowGeometry.enclosing(fittedContent) == usable)
        precondition(WindowGeometry.fittingContent(fittedContent, to: usable) == fittedContent)

        let start = CGRect(x: 200, y: 300, width: 800, height: 600)
        precondition(!WindowGeometry.moved(start, to: start.offsetBy(dx: 2, dy: 1)), "A click must not propose grouping")
        precondition(WindowGeometry.moved(start, to: start.offsetBy(dx: 50, dy: -30)))
        precondition(!WindowGeometry.moved(start, to: CGRect(x: 180, y: 300, width: 820, height: 600)), "Resizing must not count as dragging")

        let screen = CGRect(x: -1440, y: -120, width: 1440, height: 860)
        let fitted = WindowGeometry.clamped(CGRect(x: -1700, y: -400, width: 1800, height: 1000), to: screen)
        precondition(fitted == screen, "Oversized windows must fit the destination display")
        let moved = WindowGeometry.clamped(CGRect(x: -1500, y: 690, width: 500, height: 400), to: screen)
        precondition(moved == CGRect(x: -1440, y: 340, width: 500, height: 400))

        let header = WindowGeometry.headerFrame(above: start)
        let draggedHeader = header.offsetBy(dx: 90, dy: -45)
        precondition(WindowGeometry.contentFrame(below: draggedHeader, height: start.height)
                     == start.offsetBy(dx: 90, dy: -45))
        let widerHeader = CGRect(x: header.minX, y: header.minY, width: 1100, height: header.height)
        let widerContent = WindowGeometry.contentFrame(below: widerHeader, height: start.height)
        precondition(widerContent.size == CGSize(width: 1100, height: start.height))
        precondition(widerHeader.minY == widerContent.maxY)

        // Maximizing reserves space for the header AND reduces app height;
        // shifting a full-height window down would push its bottom offscreen.
        let visibleScreen = CGRect(x: 80, y: 45, width: 1360, height: 829)
        let maximized = WindowGeometry.fittingContent(visibleScreen, to: visibleScreen)
        precondition(maximized == CGRect(x: 80, y: 45, width: 1360, height: 801))
        precondition(WindowGeometry.enclosing(maximized) == visibleScreen)
        let topPinned = CGRect(x: 200, y: visibleScreen.maxY - 400, width: 800, height: 400)
        let lowered = WindowGeometry.fittingContent(topPinned, to: visibleScreen)
        precondition(lowered == topPinned.offsetBy(dx: 0, dy: -28), "Keep size when translation alone fits")
        let normal = CGRect(x: 200, y: 100, width: 800, height: 500)
        precondition(WindowGeometry.fittingContent(normal, to: visibleScreen) == normal)
        for display in [visibleScreen, CGRect(x: -1440, y: -120, width: 1440, height: 860),
                        CGRect(x: 100, y: 1080, width: 1200, height: 850)] {
            for proposed in [display, display.insetBy(dx: -200, dy: -150),
                             CGRect(x: display.minX, y: display.maxY - 200, width: 500, height: 200)] {
                let content = WindowGeometry.fittingContent(proposed, to: display)
                let whole = WindowGeometry.enclosing(content)
                precondition(display.contains(whole), "Neither app nor header may overflow the usable display")
                precondition(WindowGeometry.headerFrame(above: content).maxY <= display.maxY)
                precondition(content.minY >= display.minY)
                precondition(WindowGeometry.fittingContent(content, to: display) == content,
                             "Repeated settlement must not keep shrinking or moving the group")
            }
        }
        let displays = [CGRect(x: -1440, y: 0, width: 1440, height: 900),
                        CGRect(x: 0, y: 0, width: 1440, height: 900),
                        CGRect(x: 0, y: 900, width: 1440, height: 900)]
        precondition(WindowGeometry.screenIndex(for: CGRect(x: -20, y: 100, width: 800, height: 600), in: displays) == 1,
                     "A sliver on another monitor must not choose that monitor")
        precondition(WindowGeometry.screenIndex(for: CGRect(x: 100, y: 1000, width: 800, height: 600), in: displays) == 2)
        precondition(WindowGeometry.screenIndex(for: CGRect(x: 2000, y: 200, width: 300, height: 300), in: displays) == 1)
        precondition(WindowGeometry.screenIndex(for: normal, in: []) == nil)
        print("Geometry checks passed: multiple displays, header separation, movement, maximizing and complete group screen bounds.")
    }
}
