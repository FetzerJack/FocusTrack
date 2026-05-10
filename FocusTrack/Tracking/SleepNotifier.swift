import Foundation
import AppKit

/// Wraps `NSWorkspace.willSleepNotification` / `didWakeNotification` so
/// `IdleMonitor` can be exercised with synthetic sleep events in tests.
protocol SleepNotifier: AnyObject {
    func startObserving(
        onWillSleep: @escaping () -> Void,
        onDidWake: @escaping () -> Void
    )
    func stopObserving()
}

final class NSWorkspaceSleepNotifier: SleepNotifier {
    private var tokens: [NSObjectProtocol] = []

    func startObserving(
        onWillSleep: @escaping () -> Void,
        onDidWake: @escaping () -> Void
    ) {
        let center = NSWorkspace.shared.notificationCenter
        tokens.append(center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { _ in onWillSleep() })
        tokens.append(center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { _ in onDidWake() })
    }

    func stopObserving() {
        let center = NSWorkspace.shared.notificationCenter
        for t in tokens { center.removeObserver(t) }
        tokens.removeAll()
    }
}
