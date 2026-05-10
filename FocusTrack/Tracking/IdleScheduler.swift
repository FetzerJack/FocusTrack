import Foundation

/// Repeating timer used by `IdleMonitor`. Mirrors `HeartbeatScheduler` so
/// tests can fire ticks deterministically.
protocol IdleScheduler: AnyObject {
    func start(interval: TimeInterval, handler: @escaping () -> Void)
    func stop()
}

final class DispatchIdleScheduler: IdleScheduler {
    private var timer: DispatchSourceTimer?

    func start(interval: TimeInterval, handler: @escaping () -> Void) {
        stop()
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(1))
        t.setEventHandler { handler() }
        t.resume()
        timer = t
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }
}
