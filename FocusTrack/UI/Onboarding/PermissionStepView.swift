import SwiftUI

struct PermissionStepView: View {
    @ObservedObject var permissions: PermissionsObserver
    let onOpenSettings: () -> Void
    let onRecheck: () -> Void
    let onSkip: () -> Void
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Grant accessibility access")
                .font(.title.weight(.semibold))

            Text("FocusTrack needs Accessibility access to read window titles in the apps you chose to track. That's all it reads — no keystrokes, no clipboard. Everything stays on this Mac.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: onOpenSettings) {
                Label("Open Accessibility Settings", systemImage: "lock.shield")
                    .frame(width: 260)
            }
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)

            statusRow

            if !permissions.isTrusted {
                Text("If you've already granted access and this still says \"Waiting\", macOS sometimes caches the old state. Click Recheck, or quit and relaunch the app.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
            HStack {
                Button("Skip for now", action: onSkip)
                    .buttonStyle(.link)
                Spacer()
                Button("Recheck", action: onRecheck)
                    .disabled(permissions.isTrusted)
                Button(action: onContinue) {
                    Text("Continue").frame(width: 120)
                }
                .controlSize(.large)
                .disabled(!permissions.isTrusted)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: permissions.isTrusted) { trusted in
            if trusted { onContinue() }
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        HStack(spacing: 8) {
            if permissions.isTrusted {
                Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                Text("Accessibility granted").foregroundColor(.green)
            } else {
                ProgressView().controlSize(.small)
                Text("Waiting for permission…").foregroundColor(.secondary)
            }
        }
        .font(.callout)
    }
}
