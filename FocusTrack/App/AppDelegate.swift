import AppKit
import os

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "AppDelegate")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The unit-test bundle injects into this host app and triggers
        // applicationDidFinishLaunching. Skip real work so tests don't write
        // to the real Application Support DB or block on TCC prompts.
        if NSClassFromString("XCTestCase") != nil { return }

        logger.info("FocusTrack launching")
        DatabaseManager.bootstrap()
        logger.info("Database ready at \(DatabaseManager.defaultDatabaseURL.path, privacy: .public)")
    }

    func applicationWillTerminate(_ notification: Notification) {
        logger.info("FocusTrack terminating")
    }
}
