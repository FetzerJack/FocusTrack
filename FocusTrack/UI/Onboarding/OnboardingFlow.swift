import Foundation
import AppKit
import Combine
import os

/// Orchestrates the four onboarding steps. Owned by `OnboardingWindowController`.
@MainActor
final class OnboardingFlow: ObservableObject {
    enum Step: CaseIterable, Equatable {
        case welcome, allowlist, permission, done
    }

    @Published var step: Step = .welcome

    let allowlist: AllowlistViewModel
    let permissions: PermissionsObserver

    private let trackedAppRepo: TrackedAppRepository
    private let permissionsManager: PermissionsManager
    private let onFinish: () -> Void
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "onboarding")

    init(
        allowlist: AllowlistViewModel,
        permissions: PermissionsObserver,
        permissionsManager: PermissionsManager,
        trackedAppRepo: TrackedAppRepository,
        onFinish: @escaping () -> Void
    ) {
        self.allowlist = allowlist
        self.permissions = permissions
        self.permissionsManager = permissionsManager
        self.trackedAppRepo = trackedAppRepo
        self.onFinish = onFinish
    }

    func recheckPermission() { permissionsManager.recheckNow() }

    func advanceFromWelcome() { step = .allowlist }

    func advanceFromAllowlist() {
        do {
            try allowlist.persist(to: trackedAppRepo)
        } catch {
            logger.error("allowlist persist failed: \(error.localizedDescription)")
        }
        step = .permission
    }

    func advanceFromPermission() { step = .done }

    func finish() {
        UserDefaults.standard.set(true, forKey: "focustrack.onboarding.completed")
        onFinish()
    }

    func openAccessibilityPane() {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}
