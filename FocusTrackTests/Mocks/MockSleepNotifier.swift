import Foundation
@testable import FocusTrack

final class MockSleepNotifier: SleepNotifier {
    private var willSleep: (() -> Void)?
    private var didWake: (() -> Void)?

    private(set) var startCount = 0
    private(set) var stopCount = 0

    func startObserving(
        onWillSleep: @escaping () -> Void,
        onDidWake: @escaping () -> Void
    ) {
        startCount += 1
        willSleep = onWillSleep
        didWake = onDidWake
    }

    func stopObserving() {
        stopCount += 1
        willSleep = nil
        didWake = nil
    }

    func fireWillSleep() { willSleep?() }
    func fireDidWake() { didWake?() }
}
