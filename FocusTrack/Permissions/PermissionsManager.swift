import Foundation
import os

/// Polls `AXBridge.isProcessTrusted()` at 1 Hz on a background queue and
/// posts `trustStateChanged` on the main queue when the bool flips.
///
/// Reads from `isTrusted` happen on the main thread. The poll tick runs on
/// a background queue but never mutates `isTrusted` directly — it bounces
/// to main and updates there, so there's no data race on the property.
final class PermissionsManager {
    static let trustStateChanged = Notification.Name("FocusTrack.PermissionsManager.trustStateChanged")

    private let axBridge: AXBridge
    private let pollQueue = DispatchQueue(
        label: "com.fetzerdigital.FocusTrack.permissions",
        qos: .background
    )
    private var pollTimer: DispatchSourceTimer?
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "permissions")

    /// Always read on the main thread.
    private(set) var isTrusted: Bool

    private var started = false

    init(axBridge: AXBridge) {
        self.axBridge = axBridge
        self.isTrusted = axBridge.isProcessTrusted()
    }

    func start() {
        guard !started else { return }
        started = true
        let timer = DispatchSource.makeTimerSource(queue: pollQueue)
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in self?.poll() }
        timer.resume()
        pollTimer = timer
        logger.info("permissions polling started, initial trusted=\(self.isTrusted, privacy: .public)")
    }

    func stop() {
        pollTimer?.cancel()
        pollTimer = nil
        started = false
    }

    /// Internal hook used by tests — and by the onboarding "Recheck" button
    /// — to advance the poll synchronously instead of waiting for the timer.
    func recheckNow() { poll() }

    /// Test alias kept for clarity in test code.
    func _testPoll() { poll() }

    // MARK: -

    private func poll() {
        // Some macOS versions only refresh the TCC cache via the WithOptions
        // variant, even when prompt=false. Querying both and OR-ing the
        // result makes a grant-while-running visible without a relaunch.
        let observed = axBridge.isProcessTrusted() || axBridge.requestTrust(prompt: false)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            guard self.isTrusted != observed else { return }
            self.isTrusted = observed
            self.logger.info("trust state changed → \(observed, privacy: .public)")
            NotificationCenter.default.post(
                name: PermissionsManager.trustStateChanged,
                object: self
            )
        }
    }
}
