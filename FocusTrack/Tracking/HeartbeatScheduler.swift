import Foundation

/// Repeating-timer abstraction so tests can fire heartbeats deterministically.
protocol HeartbeatScheduler: AnyObject {
    func start(interval: TimeInterval, handler: @escaping () -> Void)
    func stop()
}

final class DispatchHeartbeatScheduler: HeartbeatScheduler {
    private var timer: DispatchSourceTimer?

    func start(interval: TimeInterval, handler: @escaping () -> Void) {
        stop()
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(250))
        t.setEventHandler { handler() }
        t.resume()
        timer = t
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }
}
