import Foundation
import CoreGraphics

nonisolated enum WindowGeometry {
    static let header: CGFloat = 28
    static let headerGap: CGFloat = 0

    // AX uses a top-left origin on the main display; AppKit uses bottom-left.
    // Do not use the union of all displays: screens above the main one have negative AX y.
    static func flip(_ rect: CGRect, mainScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    static func content(in frame: CGRect) -> CGRect {
        CGRect(x: frame.minX, y: frame.minY,
               width: max(1, frame.width), height: max(1, frame.height - WindowGeometry.header - WindowGeometry.headerGap))
    }

    static func enclosing(_ content: CGRect) -> CGRect {
        CGRect(x: content.minX, y: content.minY, width: content.width, height: content.height + WindowGeometry.header + WindowGeometry.headerGap)
    }

    static func headerFrame(above content: CGRect) -> CGRect {
        CGRect(x: content.minX, y: content.maxY + WindowGeometry.headerGap, width: content.width, height: WindowGeometry.header)
    }

    static func contentFrame(below headerFrame: CGRect, height: CGFloat) -> CGRect {
        CGRect(x: headerFrame.minX, y: headerFrame.minY - WindowGeometry.headerGap - max(1, height),
               width: headerFrame.width, height: max(1, height))
    }

    static func moved(_ initial: CGRect, to current: CGRect) -> Bool {
        hypot(initial.minX - current.minX, initial.minY - current.minY) > 6
            && abs(initial.width - current.width) < 3 && abs(initial.height - current.height) < 3
    }

    static func clamped(_ frame: CGRect, to screen: CGRect) -> CGRect {
        let size = CGSize(width: min(frame.width, screen.width), height: min(frame.height, screen.height))
        return CGRect(x: min(max(frame.minX, screen.minX), screen.maxX - size.width),
                      y: min(max(frame.minY, screen.minY), screen.maxY - size.height),
                      width: size.width, height: size.height)
    }

    /// Fit the complete group, reserving the header before limiting app height.
    /// A maximized app keeps its bottom edge instead of overflowing below it.
    static func fittingContent(_ contentFrame: CGRect, to visibleScreen: CGRect) -> CGRect {
        content(in: clamped(enclosing(contentFrame), to: visibleScreen))
    }

    /// Use the display containing most of the app, not the first intersecting
    /// display or the display that currently owns keyboard focus.
    static func screenIndex(for frame: CGRect, in screens: [CGRect]) -> Int? {
        var best: Int?
        var greatestArea: CGFloat = -1
        var nearestDistance: CGFloat = .greatestFiniteMagnitude
        let center = CGPoint(x: frame.midX, y: frame.midY)
        for (index, screen) in screens.enumerated() {
            let overlap = frame.intersection(screen)
            let area = overlap.isNull ? 0 : overlap.width * overlap.height
            let dx = max(screen.minX - center.x, 0, center.x - screen.maxX)
            let dy = max(screen.minY - center.y, 0, center.y - screen.maxY)
            let distance = dx * dx + dy * dy
            if area > greatestArea || (area == greatestArea && distance < nearestDistance) {
                best = index
                greatestArea = area
                nearestDistance = distance
            }
        }
        return best
    }
}
