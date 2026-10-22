import Foundation

@MainActor
final class FrameUpdateLoop {
    private var timer: Timer?
    private let tick: @MainActor () -> Bool
    var isRunning: Bool { timer != nil }

    init(tick: @escaping @MainActor () -> Bool) { self.tick = tick }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !self.tick() { self.stop() }
            }
        }
        // Continue through AppKit's native drag/resize event-tracking loop.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}
