import SwiftUI

struct GeneralSettingsView: View {
    @ObservedObject var context: SettingsContext
    @State private var launchAtLoginOn: Bool = false
    @State private var idleTimeoutMinutes: Double = 5
    @State private var idleHandling: IdleHandlingMode = .truncate
    @State private var alertMessage: String?

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch FocusTrack at login", isOn: $launchAtLoginOn)
                    .onChange(of: launchAtLoginOn) { _ in
                        let newValue = launchAtLoginOn
                        do { try context.launchAtLogin.setEnabled(newValue) }
                        catch {
                            alertMessage = error.localizedDescription
                            DispatchQueue.main.async {
                                self.launchAtLoginOn = !newValue
                            }
                        }
                    }
            }

            Section {
                HStack(spacing: 12) {
                    Text("Timeout")
                    Slider(value: $idleTimeoutMinutes, in: 1...30, step: 1)
                        .frame(maxWidth: .infinity)
                    Text("\(Int(idleTimeoutMinutes)) min")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 56, alignment: .trailing)
                }
                .onChange(of: idleTimeoutMinutes) { _ in
                    persistSettings { $0.idleTimeoutMinutes = Int(idleTimeoutMinutes) }
                }

                Picker("Handling", selection: $idleHandling) {
                    Text("Truncate session at idle start").tag(IdleHandlingMode.truncate)
                    Text("Include idle time in session").tag(IdleHandlingMode.include)
                }
                .pickerStyle(.radioGroup)
                .onChange(of: idleHandling) { _ in
                    persistSettings { $0.idleHandlingMode = idleHandling.rawValue }
                }
            } header: {
                Text("Idle detection")
            } footer: {
                Text("Truncate ends the session at the moment you went idle. Include leaves it running and counts the gap as idle time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Text("Keep sessions for")
                    Spacer()
                    Text("90 days").foregroundStyle(.secondary)
                }
            } header: {
                Text("Retention")
            } footer: {
                Text("Sessions older than 90 days are deleted automatically. The window is fixed for the MVP.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { loadSettings() }
        .alert("Couldn't update", isPresented: alertBinding) {
            Button("OK") { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )
    }

    private func loadSettings() {
        launchAtLoginOn = context.launchAtLogin.isEnabled
        if let s = try? context.settingsRepo.current() {
            idleTimeoutMinutes = Double(s.idleTimeoutMinutes)
            idleHandling = IdleHandlingMode(rawValue: s.idleHandlingMode) ?? .truncate
        }
    }

    private func persistSettings(_ mutate: (inout AppSettings) -> Void) {
        guard var current = try? context.settingsRepo.current() else { return }
        mutate(&current)
        try? context.settingsRepo.update(current)
    }
}
