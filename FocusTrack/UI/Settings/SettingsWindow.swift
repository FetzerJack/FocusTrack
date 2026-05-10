import AppKit
import Combine
import SwiftUI
import GRDB

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {

    private static let frameAutosaveName = "FocusTrack.SettingsWindow"

    private var onWillClose: (() -> Void)?

    static func make(
        dbQueue: DatabaseQueue,
        databaseURL: URL,
        launchAtLogin: LaunchAtLoginService,
        onWillClose: @escaping () -> Void,
        onResetAll: @escaping () -> Void
    ) -> SettingsWindowController {
        let context = SettingsContext(
            dbQueue: dbQueue,
            databaseURL: databaseURL,
            launchAtLogin: launchAtLogin,
            onResetAll: onResetAll
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Settings"
        window.center()
        window.setFrameAutosaveName(frameAutosaveName)
        window.contentView = NSHostingView(rootView: SettingsRootView(context: context))
        let controller = SettingsWindowController(window: window)
        controller.onWillClose = onWillClose
        window.delegate = controller
        return controller
    }

    func showAndActivate() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor in self.onWillClose?() }
    }
}

/// Bundle of dependencies passed into every settings tab.
@MainActor
final class SettingsContext: ObservableObject {
    let dbQueue: DatabaseQueue
    let databaseURL: URL
    let launchAtLogin: LaunchAtLoginService
    let onResetAll: () -> Void

    let trackedAppRepo: TrackedAppRepository
    let parseRuleRepo: ParseRuleRepository
    let projectRepo: ProjectRepository
    let settingsRepo: AppSettingsRepository

    init(
        dbQueue: DatabaseQueue,
        databaseURL: URL,
        launchAtLogin: LaunchAtLoginService,
        onResetAll: @escaping () -> Void
    ) {
        self.dbQueue = dbQueue
        self.databaseURL = databaseURL
        self.launchAtLogin = launchAtLogin
        self.onResetAll = onResetAll
        self.trackedAppRepo = TrackedAppRepository(dbQueue)
        self.parseRuleRepo = ParseRuleRepository(dbQueue)
        self.projectRepo = ProjectRepository(dbQueue)
        self.settingsRepo = AppSettingsRepository(dbQueue)
    }
}

struct SettingsRootView: View {
    @ObservedObject var context: SettingsContext

    var body: some View {
        TabView {
            GeneralSettingsView(context: context)
                .tabItem { Label("General", systemImage: "gear") }
            TrackedAppsSettingsView(context: context)
                .tabItem { Label("Tracked Apps", systemImage: "app.badge") }
            ParseRulesSettingsView(context: context)
                .tabItem { Label("Parse Rules", systemImage: "text.magnifyingglass") }
            ProjectsSettingsView(context: context)
                .tabItem { Label("Projects", systemImage: "folder") }
            DataSettingsView(context: context)
                .tabItem { Label("Data", systemImage: "externaldrive") }
            AboutSettingsView()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(minWidth: 720, minHeight: 560)
        .padding(20)
    }
}
