import AppKit
import SwiftUI
import os

/// Owns the menu bar status item, its popover, and the right-click menu.
/// All UI work happens on the main thread; this class is `@MainActor`.
@MainActor
final class StatusItemController: NSObject {

    private let permissions: PermissionsManager
    private let focusMonitor: FocusMonitor
    private let popoverViewModel: PopoverViewModel
    private let onOpenMainWindow: () -> Void
    private let onOpenSettings: () -> Void
    private let onTogglePauseTracking: () -> Void
    private let isPausedProvider: () -> Bool
    private let onQuit: () -> Void

    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var trustObserver: NSObjectProtocol?
    private var sessionObserver: NSObjectProtocol?
    private var outsideClickMonitor: Any?
    /// Action to fire AFTER the popover finishes closing. Required because
    /// macOS restores focus to the previously-key window when the popover
    /// retires — kicking off a window open mid-close loses that fight and
    /// the new window never becomes key.
    private var pendingAction: (() -> Void)?
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "statusitem")

    init(
        permissions: PermissionsManager,
        focusMonitor: FocusMonitor,
        popoverViewModel: PopoverViewModel,
        onOpenMainWindow: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onTogglePauseTracking: @escaping () -> Void,
        isPaused: @escaping () -> Bool,
        onQuit: @escaping () -> Void
    ) {
        self.permissions = permissions
        self.focusMonitor = focusMonitor
        self.popoverViewModel = popoverViewModel
        self.onOpenMainWindow = onOpenMainWindow
        self.onOpenSettings = onOpenSettings
        self.onTogglePauseTracking = onTogglePauseTracking
        self.isPausedProvider = isPaused
        self.onQuit = onQuit

        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        self.popover.behavior = .transient
        self.popover.animates = true

        super.init()

        configureButton()
        configurePopover()
        refreshIcon()

        trustObserver = NotificationCenter.default.addObserver(
            forName: PermissionsManager.trustStateChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshIcon() }
        }
        sessionObserver = NotificationCenter.default.addObserver(
            forName: FocusMonitor.openSessionStateChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshIcon() }
        }
    }

    deinit {
        if let t = trustObserver { NotificationCenter.default.removeObserver(t) }
        if let s = sessionObserver { NotificationCenter.default.removeObserver(s) }
    }

    /// Recompute the icon. Public so AppDelegate can poke after pause toggles.
    func refreshIcon() {
        let state = StatusItemIcon.resolveIconState(
            trusted: permissions.isTrusted,
            paused: isPausedProvider(),
            hasOpenSession: focusMonitor.hasOpenSession
        )
        statusItem.button?.image = StatusItemIcon.image(for: state)
    }

    // MARK: -

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleClick(_:))
        // Receive both left- and right-clicks via the same action.
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func configurePopover() {
        let view = PopoverContentView(
            viewModel: popoverViewModel,
            onOpenMainWindow: { [weak self] in self?.queueAndClose(action: self?.onOpenMainWindow) },
            onOpenSettings: { [weak self] in self?.queueAndClose(action: self?.onOpenSettings) }
        )
        popover.contentViewController = NSHostingController(rootView: view)
        popover.delegate = self
    }

    private func queueAndClose(action: (() -> Void)?) {
        pendingAction = action
        popover.performClose(nil)
    }

    // MARK: - Click handling

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }
        let isRightClick = event.type == .rightMouseUp
        let isOptionClick = event.modifierFlags.contains(.option)
        if isRightClick || isOptionClick {
            showMenu(from: sender)
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // Intentionally do NOT call NSApp.activate here — for LSUIElement
        // apps, activating turns the popover into a regular keyed window,
        // which breaks `.transient` auto-dismiss when the user clicks
        // outside it. Main window / settings paths do their own activation
        // when needed.
    }

    private func showMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()

        let openItem = NSMenuItem(
            title: "Open Main Window",
            action: #selector(menuOpenMainWindow),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(menuOpenSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let pauseLabel = isPausedProvider() ? "Resume Tracking" : "Pause Tracking"
        let pauseItem = NSMenuItem(
            title: pauseLabel,
            action: #selector(menuTogglePause),
            keyEquivalent: ""
        )
        pauseItem.target = self
        menu.addItem(pauseItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit FocusTrack",
            action: #selector(menuQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        // Setting `statusItem.menu` and performing a click is the canonical
        // way to show a transient menu without losing left-click handling.
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuOpenMainWindow() { onOpenMainWindow() }
    @objc private func menuOpenSettings() { onOpenSettings() }
    @objc private func menuTogglePause() {
        onTogglePauseTracking()
        refreshIcon()
    }
    @objc private func menuQuit() { onQuit() }
}

// MARK: - NSPopoverDelegate

extension StatusItemController: NSPopoverDelegate {
    nonisolated func popoverWillShow(_ notification: Notification) {
        Task { @MainActor in
            self.popoverViewModel.startObserving()
            self.startOutsideClickMonitor()
        }
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        Task { @MainActor in
            self.popoverViewModel.stopObserving()
            self.stopOutsideClickMonitor()
            // Run any deferred action only after the popover has retired
            // and macOS has settled focus.
            let action = self.pendingAction
            self.pendingAction = nil
            action?()
        }
    }

    /// `.transient` auto-dismiss on outside click is unreliable for
    /// LSUIElement apps with `.accessory` activation policy. A global
    /// event monitor is the canonical workaround used by most menu-bar
    /// apps. The monitor only fires for events delivered to OTHER apps,
    /// so clicks inside our own popover do not close it.
    private func startOutsideClickMonitor() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.popover.performClose(nil)
            }
        }
    }

    private func stopOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }
}
