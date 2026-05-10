import SwiftUI

struct DoneStepView: View {
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundColor(.green)
            Text("You're all set")
                .font(.largeTitle.weight(.semibold))
            Text("FocusTrack now lives in your menu bar — click the icon any time to see today's breakdown.")
                .font(.title3)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer()
            Button(action: onDone) {
                Text("Done").frame(width: 120)
            }
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            Spacer().frame(height: 24)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
