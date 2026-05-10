import AppKit
import os

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "AppDelegate")

    private var focusMonitor: FocusMonitor?
    private var idleMonitor: IdleMonitor?
    private var sessionManager: SessionManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The unit-test bundle injects into this host app and triggers
        // applicationDidFinishLaunching. Skip real work so tests don't write
        // to the real Application Support DB or block on TCC prompts.
        if NSClassFromString("XCTestCase") != nil { return }

        logger.info("FocusTrack launching")
        DatabaseManager.bootstrap()
        let dbQueue = DatabaseManager.shared.dbQueue

        let trackedApps = TrackedAppRepository(dbQueue)
        let sessions = SessionRepository(dbQueue)
        let parseRules = ParseRuleRepository(dbQueue)
        let settings = AppSettingsRepository(dbQueue)

        let rulesEngine = RulesEngine(parseRules: parseRules)
        let sessionManager = SessionManager(sessions: sessions, nameExtractor: rulesEngine)

        let axBridge = AXBridgeImpl()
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

        self.sessionManager = sessionManager
        self.focusMonitor = focusMonitor
        self.idleMonitor = idleMonitor

        if axBridge.isProcessTrusted() {
            focusMonitor.start()
            idleMonitor.start()
            logger.info("Focus + idle tracking started")
        } else {
            logger.warning("AX permission not granted; tracking disabled (Pass 4 will handle prompting)")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        idleMonitor?.stop()
        focusMonitor?.stop()
        do { try sessionManager?.finalizeOpenSession() } catch {
            logger.error("finalize open session failed: \(error.localizedDescription)")
        }
        logger.info("FocusTrack terminating")
    }
}
