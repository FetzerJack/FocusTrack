import SwiftUI

struct WelcomeStepView: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "clock.badge.fill")
                .font(.system(size: 56))
                .foregroundColor(.accentColor)
            Text("Welcome to FocusTrack")
                .font(.largeTitle.weight(.semibold))
            Text("Track time across the apps you choose, automatically.\nNo timers, no manual logging — just your menu bar.")
                .font(.title3)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button(action: onContinue) {
                Text("Continue").frame(width: 120)
            }
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            Spacer().frame(height: 24)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
