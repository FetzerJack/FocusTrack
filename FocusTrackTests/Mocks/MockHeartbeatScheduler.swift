import Foundation
@testable import FocusTrack

/// Records start/stop calls and exposes a manual `fire()` for tests.
final class MockHeartbeatScheduler: HeartbeatScheduler {
    private(set) var lastInterval: TimeInterval?
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private var handler: (() -> Void)?

    func start(interval: TimeInterval, handler: @escaping () -> Void) {
        startCount += 1
        lastInterval = interval
        self.handler = handler
    }

    func stop() {
        stopCount += 1
        handler = nil
    }

    func fire() { handler?() }
}
