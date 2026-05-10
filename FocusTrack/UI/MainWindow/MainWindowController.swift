import AppKit
import SwiftUI

/// Pass 4 placeholder. Pass 5 swaps the body for the real Summary /
/// Timeline / Unattributed split-view.
@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate {

    private static let frameAutosaveName = "FocusTrack.MainWindow"

    private var onWillClose: (() -> Void)?

    /// Convenience that hosts the same placeholder content for the
    /// "Settings…" menu item; Pass 5 will give Settings its own controller.
    static func makePlaceholder(title: String, onWillClose: @escaping () -> Void) -> MainWindowController {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.center()
        window.setFrameAutosaveName(frameAutosaveName)
        let view = NSHostingView(rootView: PlaceholderView(title: title))
        window.contentView = view
        let controller = MainWindowController(window: window)
        controller.onWillClose = onWillClose
        window.delegate = controller
        return controller
    }

    func showAndActivate() {
        // Activate the app FIRST. From a `.accessory` (LSUIElement) baseline,
        // `makeKeyAndOrderFront` will not bring the window forward unless
        // the app is already the active application.
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor in self.onWillClose?() }
    }
}

private struct PlaceholderView: View {
    let title: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "hammer")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            Text(title)
                .font(.title2.weight(.semibold))
            Text("Lands in Pass 5.")
                .font(.callout)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
