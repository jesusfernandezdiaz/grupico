import AppKit
import QuartzCore

@MainActor
final class FrameUpdateLoop {
    // CADisplayLink retains its target; the target must not retain this loop.
    @MainActor private final class Driver: NSObject {
        weak var owner: FrameUpdateLoop?

        @objc func update(_ link: CADisplayLink) {
            guard let owner else { link.invalidate(); return }
            let interval = link.targetTimestamp - link.timestamp
            if interval.isFinite && interval > 0 { owner.frameInterval = interval }
            if !owner.tick() { owner.stop() }
        }
    }

    private var displayLink: CADisplayLink?
    private let tick: @MainActor () -> Bool
    var isRunning: Bool { displayLink != nil }
    private(set) var frameInterval: TimeInterval = 1.0 / 60.0

    init(tick: @escaping @MainActor () -> Bool) { self.tick = tick }

    deinit { displayLink?.invalidate() }

    func start(for window: NSWindow) {
        guard displayLink == nil else { return }
        let driver = Driver()
        driver.owner = self
        // AppKit follows the window's display, including changes between monitors.
        let link = window.displayLink(target: driver, selector: #selector(Driver.update(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        // Keep receiving frames inside AppKit's native drag/resize tracking loop.
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }
}
