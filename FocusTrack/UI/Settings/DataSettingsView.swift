import SwiftUI
import AppKit
import GRDB
import UniformTypeIdentifiers

struct DataSettingsView: View {
    @ObservedObject var context: SettingsContext
    @State private var rangePreset: DateRangePreset = .last7Days
    @State private var customStart: Date = Date()
    @State private var customEnd: Date = Date()
    @State private var dbSizeLabel: String = "—"
    @State private var eraseConfirmVisible = false
    @State private var lastErrorMessage: String?

    private var resolvedRange: DateRange {
        DateRangeResolver.resolve(
            preset: rangePreset, customStart: customStart, customEnd: customEnd
        )
    }

    var body: some View {
        Form {
            Section("Export") {
                Picker("Range", selection: $rangePreset) {
                    ForEach(DateRangePreset.allCases) { p in
                        Text(p.label).tag(p)
                    }
                }
                if rangePreset == .custom {
                    DatePicker("From", selection: $customStart, displayedComponents: .date)
                    DatePicker("To", selection: $customEnd, in: customStart..., displayedComponents: .date)
                }
                HStack {
                    Button("Export Per-Session CSV") { exportPerSession() }
                    Button("Export Daily Rollup CSV") { exportDailyRollup() }
                    Spacer()
                }
            }

            Section("Database") {
                HStack {
                    Text("Location")
                    Spacer()
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([context.databaseURL])
                    }
                }
                HStack {
                    Text("Size")
                    Spacer()
                    Text(dbSizeLabel).foregroundColor(.secondary).monospacedDigit()
                }
            }

            Section("Reset") {
                Button(role: .destructive) {
                    eraseConfirmVisible = true
                } label: {
                    Text("Erase All Data…")
                }
                Text("Drops every table, re-seeds defaults, and re-runs onboarding on the next launch.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { refreshDatabaseSize() }
        .confirmationDialog(
            "Erase all FocusTrack data?",
            isPresented: $eraseConfirmVisible,
            titleVisibility: .visible
        ) {
            Button("Erase Everything", role: .destructive) { eraseAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes all sessions, projects, parse rules, and tracked apps. This cannot be undone.")
        }
        .alert("Couldn't export", isPresented: errorBinding) {
            Button("OK") { lastErrorMessage = nil }
        } message: {
            Text(lastErrorMessage ?? "")
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { lastErrorMessage != nil },
            set: { if !$0 { lastErrorMessage = nil } }
        )
    }

    // MARK: - Export

    private func exportPerSession() {
        runExport(suggestedName: SessionCSVExporter.suggestedFilename(range: resolvedRange)) { url in
            try SessionCSVExporter(dbQueue: context.dbQueue).export(range: resolvedRange, to: url)
        }
    }

    private func exportDailyRollup() {
        runExport(suggestedName: DailyRollupCSVExporter.suggestedFilename(range: resolvedRange)) { url in
            try DailyRollupCSVExporter(dbQueue: context.dbQueue).export(range: resolvedRange, to: url)
        }
    }

    private func runExport(suggestedName: String, _ writer: (URL) throws -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try writer(url) }
        catch { lastErrorMessage = error.localizedDescription }
    }

    // MARK: - Reset

    private func eraseAll() {
        do {
            try context.dbQueue.write { db in
                for table in ["sessions", "projects", "parse_rules", "tracked_apps", "settings"] {
                    try db.execute(sql: "DELETE FROM \(table)")
                }
            }
            // Trigger onboarding next time and let AppDelegate orchestrate.
            UserDefaults.standard.removeObject(forKey: "focustrack.onboarding.completed")
            context.onResetAll()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
        refreshDatabaseSize()
    }

    private func refreshDatabaseSize() {
        let size = (try? FileManager.default.attributesOfItem(atPath: context.databaseURL.path)[.size] as? NSNumber)?.intValue
        if let size = size {
            let bcf = ByteCountFormatter()
            bcf.allowedUnits = [.useKB, .useMB]
            bcf.countStyle = .file
            dbSizeLabel = bcf.string(fromByteCount: Int64(size))
        } else {
            dbSizeLabel = "—"
        }
    }
}
