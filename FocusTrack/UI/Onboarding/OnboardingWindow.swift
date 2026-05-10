import AppKit
import SwiftUI

@MainActor
final class OnboardingWindowController: NSWindowController {

    private let flow: OnboardingFlow

    init(flow: OnboardingFlow) {
        self.flow = flow
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "FocusTrack"
        window.isReleasedWhenClosed = false
        window.center()
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true

        super.init(window: window)

        window.contentView = NSHostingView(rootView: OnboardingRootView(flow: flow))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func showAndActivate() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct OnboardingRootView: View {
    @ObservedObject var flow: OnboardingFlow

    var body: some View {
        Group {
            switch flow.step {
            case .welcome:
                WelcomeStepView(onContinue: { flow.advanceFromWelcome() })
            case .allowlist:
                AllowlistStepView(
                    viewModel: flow.allowlist,
                    onContinue: { flow.advanceFromAllowlist() }
                )
            case .permission:
                PermissionStepView(
                    permissions: flow.permissions,
                    onOpenSettings: { flow.openAccessibilityPane() },
                    onRecheck: { flow.recheckPermission() },
                    onSkip: { flow.advanceFromPermission() },
                    onContinue: { flow.advanceFromPermission() }
                )
            case .done:
                DoneStepView(onDone: { flow.finish() })
            }
        }
        .frame(width: 640, height: 480)
    }
}
