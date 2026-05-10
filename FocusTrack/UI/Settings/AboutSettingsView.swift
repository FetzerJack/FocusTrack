import SwiftUI

struct AboutSettingsView: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "clock.badge.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            Text("FocusTrack")
                .font(.title.weight(.semibold))
            Text("Version \(versionString)")
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Text("Local-only, automatic time tracking for the apps you choose.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
            GroupBox {
                VStack(spacing: 4) {
                    Text("Acknowledgements")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("GRDB.swift — github.com/groue/GRDB.swift")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .padding(.horizontal, 24)
            Spacer().frame(height: 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
    }

    private var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }
}
