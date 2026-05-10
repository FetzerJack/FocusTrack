import AppKit
import SwiftUI
import GRDB

@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate {

    private static let frameAutosaveName = "FocusTrack.MainWindow"

    private let viewModel: MainWindowViewModel
    private var onWillClose: (() -> Void)?

    static func make(
        dbQueue: DatabaseQueue,
        permissions: PermissionsManager,
        onOpenSettings: @escaping () -> Void,
        onWillClose: @escaping () -> Void
    ) -> MainWindowController {
        let viewModel = MainWindowViewModel(dbQueue: dbQueue, permissions: permissions)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1200, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "FocusTrack"
        window.center()
        window.setFrameAutosaveName(frameAutosaveName)
        let root = MainContentView(viewModel: viewModel, onOpenSettings: onOpenSettings)
        window.contentView = NSHostingView(rootView: root)
        let controller = MainWindowController(window: window, viewModel: viewModel)
        controller.onWillClose = onWillClose
        window.delegate = controller
        return controller
    }

    private init(window: NSWindow, viewModel: MainWindowViewModel) {
        self.viewModel = viewModel
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func showAndActivate() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor in self.onWillClose?() }
    }
}
