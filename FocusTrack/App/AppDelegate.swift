import AppKit
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "AppDelegate")

    private static let onboardingCompletedKey = "focustrack.onboarding.completed"

    // Pass 2/3 services
    private var sessionManager: SessionManager?
    private var focusMonitor: FocusMonitor?
    private var idleMonitor: IdleMonitor?

    // Pass 4 services
    private var permissions: PermissionsManager?
    private var statusItem: StatusItemController?
    private var mainWindow: MainWindowController?
    private var settingsWindow: MainWindowController?
    private var onboarding: OnboardingWindowController?

    // Repos kept around for the onboarding flow (writes via TrackedAppRepository).
    private var trackedAppRepo: TrackedAppRepository?

    private var trustObserver: NSObjectProtocol?
    private var keepaliveTimer: Timer?
    private var isPaused: Bool = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Test host injects via XCTestCase; skip real wiring so tests don't
        // touch the user's Application Support directory or trigger onboarding.
        if NSClassFromString("XCTestCase") != nil { return }

        logger.info("FocusTrack launching")
        DatabaseManager.bootstrap()
        let dbQueue = DatabaseManager.shared.dbQueue

        let trackedApps = TrackedAppRepository(dbQueue)
        let sessions = SessionRepository(dbQueue)
        let parseRules = ParseRuleRepository(dbQueue)
        let settings = AppSettingsRepository(dbQueue)
        self.trackedAppRepo = trackedApps

        let rulesEngine = RulesEngine(parseRules: parseRules)
        let sessionManager = SessionManager(sessions: sessions, nameExtractor: rulesEngine)

        // Reconcile any session left dangling by a prior crash / force-quit.
        // ended_at is set to the row's existing updated_at — our best
        // estimate of the last time the app was alive. Done before
        // monitors start so we never see an "already-open" session.
        do { try sessionManager.closeOrphanSessions() } catch {
            logger.error("closeOrphanSessions failed: \(error.localizedDescription)")
        }

        let axBridge = AXBridgeImpl()
        // Registers the app with TCC if it isn't already — improves the
        // chance that AX grants made while the app is running become
        // visible without a relaunch. Suppresses the system prompt.
        _ = axBridge.requestTrust(prompt: false)
        let focusMonitor = FocusMonitor(
            axBridge: axBridge,
            workspace: NSWorkspaceNotifier(),
            heartbeat: DispatchHeartbeatScheduler(),
            trackedApps: trackedApps,
            settings: settings,
            onFocusChange: { [weak sessionManager] event in
                do {
                    try sessionManager?.handle(event: event)
                } catch {
                    Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "sessions")
                        .error("session handle failed: \(error.localizedDescription)")
                }
            }
        )
        let idleMonitor = IdleMonitor(
            idleSource: CGEventIdleSource(),
            scheduler: DispatchIdleScheduler(),
            sleepNotifier: NSWorkspaceSleepNotifier(),
            settings: settings,
            sink: sessionManager
        )
        let permissions = PermissionsManager(axBridge: axBridge)

        self.sessionManager = sessionManager
        self.focusMonitor = focusMonitor
        self.idleMonitor = idleMonitor
        self.permissions = permissions

        permissions.start()

        let popoverVM = PopoverViewModel(
            dbQueue: dbQueue,
            permissions: permissions,
            focusMonitor: focusMonitor
        )
        let statusItem = StatusItemController(
            permissions: permissions,
            focusMonitor: focusMonitor,
            popoverViewModel: popoverVM,
            onOpenMainWindow: { [weak self] in self?.openMainWindow() },
            onOpenSettings: { [weak self] in self?.openSettingsWindow() },
            onTogglePauseTracking: { [weak self] in self?.togglePauseTracking() },
            isPaused: { [weak self] in self?.isPaused ?? false },
            onQuit: { NSApp.terminate(nil) }
        )
        self.statusItem = statusItem

        trustObserver = NotificationCenter.default.addObserver(
            forName: PermissionsManager.trustStateChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.handleTrustStateChange() }
        }

        let onboardingCompleted = UserDefaults.standard.bool(
            forKey: AppDelegate.onboardingCompletedKey
        )
        if !onboardingCompleted {
            presentOnboarding()
        } else {
            // Self-heal stale tracked_apps metadata (display name, icon)
            // for users whose rows were captured under old logic.
            AllowlistViewModel.refreshMetadata(in: trackedApps)
            NSApp.setActivationPolicy(.accessory)
            startMonitorsIfTrusted()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopKeepaliveTimer()
        idleMonitor?.stop()
        focusMonitor?.stop()
        permissions?.stop()
        do { try sessionManager?.finalizeOpenSession() } catch {
            logger.error("finalize open session failed: \(error.localizedDescription)")
        }
        if let token = trustObserver { NotificationCenter.default.removeObserver(token) }
        logger.info("FocusTrack terminating")
    }

    // MARK: - Onboarding

    private func presentOnboarding() {
        guard let permissions = permissions, let trackedAppRepo = trackedAppRepo else {
            logger.error("presentOnboarding: missing permissions or trackedAppRepo")
            return
        }
        NSApp.setActivationPolicy(.regular)
        let allowlist = AllowlistViewModel.loadFromDisk()
        let observer = PermissionsObserver(manager: permissions)
        let flow = OnboardingFlow(
            allowlist: allowlist,
            permissions: observer,
            permissionsManager: permissions,
            trackedAppRepo: trackedAppRepo,
            onFinish: { [weak self] in self?.finishOnboarding() }
        )
        let window = OnboardingWindowController(flow: flow)
        self.onboarding = window
        window.showAndActivate()
    }

    private func finishOnboarding() {
        onboarding?.close()
        onboarding = nil
        NSApp.setActivationPolicy(.accessory)
        startMonitorsIfTrusted()
    }

    // MARK: - Trust transitions

    private func handleTrustStateChange() {
        guard let permissions = permissions else { return }
        if permissions.isTrusted {
            startMonitorsIfTrusted()
        } else {
            // Revocation: stop monitors and close any open session.
            stopKeepaliveTimer()
            focusMonitor?.stop()
            idleMonitor?.stop()
            do { try sessionManager?.finalizeOpenSession() } catch {
                logger.error("finalize on revoke failed: \(error.localizedDescription)")
            }
            statusItem?.refreshIcon()
        }
    }

    private func startMonitorsIfTrusted() {
        guard let permissions = permissions, permissions.isTrusted, !isPaused else { return }
        focusMonitor?.start()
        idleMonitor?.start()
        startKeepaliveTimer()
        statusItem?.refreshIcon()
        logger.info("Monitors started")
    }

    /// 30-second timer that bumps `updated_at` on the currently-open session
    /// so a crash / force-quit leaves a fresh timestamp for the orphan-close
    /// path on next launch. Worst-case data loss on crash: ~30s.
    private func startKeepaliveTimer() {
        guard keepaliveTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.sessionManager?.touchOpenSession() }
        }
        RunLoop.main.add(timer, forMode: .common)
        keepaliveTimer = timer
    }

    private func stopKeepaliveTimer() {
        keepaliveTimer?.invalidate()
        keepaliveTimer = nil
    }

    // MARK: - Pause / resume

    private func togglePauseTracking() {
        if isPaused {
            isPaused = false
            startMonitorsIfTrusted()
            logger.info("Tracking resumed")
        } else {
            isPaused = true
            stopKeepaliveTimer()
            focusMonitor?.pause()
            idleMonitor?.stop()
            do { try sessionManager?.finalizeOpenSession() } catch {
                logger.error("finalize on pause failed: \(error.localizedDescription)")
            }
            statusItem?.refreshIcon()
            logger.info("Tracking paused")
        }
    }

    // MARK: - Windows

    private func openMainWindow() {
        if mainWindow == nil {
            mainWindow = MainWindowController.makePlaceholder(title: "FocusTrack") { [weak self] in
                self?.handleRegularWindowWillClose()
            }
        }
        NSApp.setActivationPolicy(.regular)
        mainWindow?.showAndActivate()
    }

    private func openSettingsWindow() {
        if settingsWindow == nil {
            settingsWindow = MainWindowController.makePlaceholder(title: "Settings") { [weak self] in
                self?.handleRegularWindowWillClose()
            }
        }
        NSApp.setActivationPolicy(.regular)
        settingsWindow?.showAndActivate()
    }

    /// `windowWillClose` fires before `isVisible` flips to false, so defer
    /// the policy check by one runloop tick. Drop to `.accessory` only
    /// when no regular-policy window is still on screen.
    private func handleRegularWindowWillClose() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let mainVisible = self.mainWindow?.window?.isVisible ?? false
            let settingsVisible = self.settingsWindow?.window?.isVisible ?? false
            if !mainVisible && !settingsVisible {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}
