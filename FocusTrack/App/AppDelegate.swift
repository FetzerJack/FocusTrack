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
    private var onboarding: OnboardingWindowController?

    // Pass 5 services
    private var mainWindow: MainWindowController?
    private var settingsWindow: SettingsWindowController?
    private var retentionService: RetentionService?
    private var launchAtLogin: LaunchAtLoginService?

    // Repos kept around for the onboarding flow + reset path.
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
        do { try sessionManager.closeOrphanSessions() } catch {
            logger.error("closeOrphanSessions failed: \(error.localizedDescription)")
        }

        let axBridge = AXBridgeImpl()
        // Registers the app with TCC if it isn't already so a grant made
        // while running becomes visible without a relaunch.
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
            },
            onLostFocus: { [weak sessionManager] in
                do { try sessionManager?.finalizeOpenSession() } catch {
                    Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "sessions")
                        .error("finalize on lost focus failed: \(error.localizedDescription)")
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
        let retention = RetentionService(dbQueue: dbQueue, settings: settings)
        let launchAtLogin = LaunchAtLoginService()

        self.sessionManager = sessionManager
        self.focusMonitor = focusMonitor
        self.idleMonitor = idleMonitor
        self.permissions = permissions
        self.retentionService = retention
        self.launchAtLogin = launchAtLogin

        permissions.start()

        // Run retention once at launch (long-quit users get cleaned up
        // promptly), then schedule the periodic timer.
        do { _ = try retention.runOnce() } catch {
            logger.error("retention runOnce failed: \(error.localizedDescription)")
        }
        retention.start()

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
        retentionService?.stop()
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
        guard let permissions = permissions else { return }
        if mainWindow == nil {
            mainWindow = MainWindowController.make(
                dbQueue: DatabaseManager.shared.dbQueue,
                permissions: permissions,
                onOpenSettings: { [weak self] in self?.openSettingsWindow() },
                onWillClose: { [weak self] in self?.handleRegularWindowWillClose() }
            )
        }
        NSApp.setActivationPolicy(.regular)
        mainWindow?.showAndActivate()
    }

    private func openSettingsWindow() {
        guard let launchAtLogin = launchAtLogin else { return }
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController.make(
                dbQueue: DatabaseManager.shared.dbQueue,
                databaseURL: DatabaseManager.defaultDatabaseURL,
                launchAtLogin: launchAtLogin,
                onWillClose: { [weak self] in self?.handleRegularWindowWillClose() },
                onResetAll: { [weak self] in self?.handleResetAll() }
            )
        }
        NSApp.setActivationPolicy(.regular)
        settingsWindow?.showAndActivate()
    }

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

    /// User invoked Settings → Erase All Data. Tear down monitors, force the
    /// next launch back through onboarding, then quit so the user gets a
    /// clean process on relaunch (avoids re-seeding state in this process).
    private func handleResetAll() {
        stopKeepaliveTimer()
        focusMonitor?.stop()
        idleMonitor?.stop()
        do { try sessionManager?.finalizeOpenSession() } catch { }
        // Re-run seeder so default settings + builtin rules come back.
        do {
            try Seeder.seedIfNeeded(in: DatabaseManager.shared.dbQueue)
        } catch {
            logger.error("re-seed after reset failed: \(error.localizedDescription)")
        }
        NSApp.terminate(nil)
    }
}
