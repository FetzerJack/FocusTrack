import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct TrackedAppsSettingsView: View {
    @ObservedObject var context: SettingsContext
    @State private var apps: [TrackedApp] = []
    @State private var removalCandidate: TrackedApp?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("\(apps.count) tracked")
                    .foregroundStyle(.secondary)
                    .font(.callout)
                Spacer()
                Button(action: addApp) {
                    Label("Add App…", systemImage: "plus")
                }
                .controlSize(.regular)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.regularMaterial)

            Divider()

            List {
                ForEach(apps, id: \.id) { app in
                    HStack(spacing: 12) {
                        AppIconView(data: app.iconData)
                            .frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.displayName)
                                .font(.callout)
                            Text(app.bundleId)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { app.enabled },
                            set: { newValue in setEnabled(app: app, enabled: newValue) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        Button(role: .destructive) { removalCandidate = app } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
        .onAppear(perform: reload)
        .confirmationDialog(
            "Remove this app from tracking?",
            isPresented: removalDialogVisible,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let app = removalCandidate { remove(app: app) }
                removalCandidate = nil
            }
            Button("Cancel", role: .cancel) { removalCandidate = nil }
        } message: {
            Text("Existing sessions are kept. You can re-add the app later.")
        }
    }

    private var removalDialogVisible: Binding<Bool> {
        Binding(
            get: { removalCandidate != nil },
            set: { if !$0 { removalCandidate = nil } }
        )
    }

    private func reload() {
        apps = (try? context.trackedAppRepo.fetchAll()) ?? []
    }

    private func setEnabled(app: TrackedApp, enabled: Bool) {
        var updated = app
        updated.enabled = enabled
        try? context.trackedAppRepo.update(updated)
        reload()
    }

    private func remove(app: TrackedApp) {
        try? context.trackedAppRepo.softDelete(app.id)
        reload()
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "Choose an app to track"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let bundle = Bundle(url: url),
              let bundleId = bundle.bundleIdentifier else { return }
        let displayName = url.deletingPathExtension().lastPathComponent
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        let iconData = pngData(from: icon)
        if let existing = try? context.trackedAppRepo.findByBundleId(bundleId) {
            var updated = existing
            updated.displayName = displayName
            updated.appPath = url.path
            updated.iconData = iconData
            updated.enabled = true
            try? context.trackedAppRepo.update(updated)
        } else {
            let new = TrackedApp(
                bundleId: bundleId,
                displayName: displayName,
                appPath: url.path,
                iconData: iconData,
                enabled: true
            )
            try? context.trackedAppRepo.insert(new)
        }
        reload()
    }

    private func pngData(from image: NSImage) -> Data? {
        let size = NSSize(width: 64, height: 64)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width),
            pixelsHigh: Int(size.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
