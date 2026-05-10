import Foundation
import os

/// Narrow surface IdleMonitor needs from SessionManager. Keeping it explicit
/// (and protocol-based) lets us unit-test the monitor against a recording
/// double without touching GRDB.
protocol IdleSink: AnyObject {
    func applyIdleTruncation(at idleStart: Date)
    func beginIdleAccumulation(from idleStart: Date)
    func endIdleAccumulation(at idleEnd: Date)
}

/// Polls `IdleSource` every 30s and applies the configured idle handling
/// when the user crosses the idle threshold. Spec §5.3.
///
/// Threading: the scheduler fires on the main run loop, sleep notifications
/// also on main, so all state is touched from the main thread.
final class IdleMonitor {

    private let idleSource: IdleSource
    private let scheduler: IdleScheduler
    private let sleepNotifier: SleepNotifier
    private let settings: AppSettingsLookup
    private weak var sink: IdleSink?
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "idle")

    private let tickInterval: TimeInterval

    /// True between idle threshold being crossed and the user returning.
    private var wasIdle = false
    private var started = false

    init(
        idleSource: IdleSource,
        scheduler: IdleScheduler,
        sleepNotifier: SleepNotifier,
        settings: AppSettingsLookup,
        sink: IdleSink,
        tickInterval: TimeInterval = 30
    ) {
        self.idleSource = idleSource
        self.scheduler = scheduler
        self.sleepNotifier = sleepNotifier
        self.settings = settings
        self.sink = sink
        self.tickInterval = tickInterval
    }

    func start() {
        guard !started else { return }
        started = true

        sleepNotifier.startObserving(
            onWillSleep: { [weak self] in self?.handleWillSleep() },
            onDidWake: { [weak self] in self?.handleDidWake() }
        )
        scheduler.start(interval: tickInterval) { [weak self] in self?.tick() }
    }

    func stop() {
        guard started else { return }
        started = false
        scheduler.stop()
        sleepNotifier.stopObserving()
        wasIdle = false
    }

    // MARK: - Internal hooks for tests

    func _testTick() { tick() }
    func _testFireWillSleep() { handleWillSleep() }
    func _testFireDidWake() { handleDidWake() }

    // MARK: -

    private func tick() {
        // Defensive: a queued tick can fire after stop() in some scheduler
        // configurations. Drop it.
        guard started else { return }
        let idleSeconds = idleSource.secondsSinceLastInput()
        let (thresholdSeconds, mode) = currentSettingsSnapshot()

        if idleSeconds >= thresholdSeconds {
            guard !wasIdle else { return }
            // Newly crossed the threshold.
            let idleStart = Date().addingTimeInterval(-idleSeconds)
            wasIdle = true
            switch mode {
            case .truncate:
                sink?.applyIdleTruncation(at: idleStart)
            case .include:
                sink?.beginIdleAccumulation(from: idleStart)
            }
        } else {
            guard wasIdle else { return }
            // User has returned.
            wasIdle = false
            switch mode {
            case .include:
                sink?.endIdleAccumulation(at: Date())
            case .truncate:
                // Nothing to do; the next FocusEvent will open a new session.
                break
            }
        }
    }

    private func handleWillSleep() {
        guard started else { return }
        let (_, mode) = currentSettingsSnapshot()
        let now = Date()
        // Don't double-apply if we already detected idle on the prior tick.
        guard !wasIdle else { return }
        wasIdle = true
        switch mode {
        case .truncate:
            sink?.applyIdleTruncation(at: now)
        case .include:
            sink?.beginIdleAccumulation(from: now)
        }
    }

    private func handleDidWake() {
        guard started else { return }
        // Reset and let the next tick reassess via the OS idle counter.
        wasIdle = false
    }

    private func currentSettingsSnapshot() -> (threshold: TimeInterval, mode: IdleHandlingMode) {
        let s = (try? settings.current()) ?? AppSettings()
        let threshold = TimeInterval(s.idleTimeoutMinutes) * 60
        let mode = IdleHandlingMode(rawValue: s.idleHandlingMode) ?? .truncate
        return (threshold, mode)
    }
}
