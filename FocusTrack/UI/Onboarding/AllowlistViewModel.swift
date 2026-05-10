import Foundation
import AppKit
import Combine
import os

/// Discovers installed apps and lets the user pick which ones to track.
/// Pure logic is exposed via `static` helpers so it can be unit-tested
/// without touching the file system.
@MainActor
final class AllowlistViewModel: ObservableObject {

    struct AppItem: Identifiable, Equatable {
        let id: String              // bundleId
        let bundleId: String
        let displayName: String
        let path: String
        var iconData: Data?
        var selected: Bool
    }

    @Published var items: [AppItem] = []
    @Published var filter: String = ""

    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "onboarding")

    /// Bundle IDs that should ship pre-checked when discovered.
    static let preCheckedExact: Set<String> = [
        "com.apple.dt.Xcode",
        "com.microsoft.VSCode",
        "com.figma.Desktop",
        "com.jetbrains.intellij",
        "com.jetbrains.intellij.ce",
        "com.jetbrains.pycharm",
        "com.jetbrains.pycharm.ce",
        "com.jetbrains.goland",
        "com.jetbrains.WebStorm",
        "com.jetbrains.rider",
        "com.jetbrains.CLion",
        "com.jetbrains.AppCode",
    ]
    /// Glob patterns evaluated against each bundle ID. We use simple "*"
    /// suffix matching today; this is enough for `com.adobe.PremierePro.*`
    /// across versions.
    static let preCheckedPatterns: [String] = [
        "com.adobe.PremierePro.*",
    ]

    static func shouldPreCheck(bundleId: String) -> Bool {
        if preCheckedExact.contains(bundleId) { return true }
        return preCheckedPatterns.contains { pattern in
            globMatch(pattern: pattern, candidate: bundleId)
        }
    }

    /// Trivially supports patterns ending with `*`. Sufficient for our
    /// needs; expand later if the rule set grows more complex.
    static func globMatch(pattern: String, candidate: String) -> Bool {
        if pattern.hasSuffix("*") {
            let prefix = String(pattern.dropLast())
            return candidate.hasPrefix(prefix)
        }
        return pattern == candidate
    }

    init(items: [AppItem]) {
        self.items = items
    }

    /// Convenience for production use — scans /Applications and ~/Applications
    /// and pre-checks recognized bundle IDs.
    @MainActor
    static func loadFromDisk() -> AllowlistViewModel {
        let scanned = scanApplications()
        let items = scanned.map { app in
            AppItem(
                id: app.bundleId,
                bundleId: app.bundleId,
                displayName: app.displayName,
                path: app.path,
                iconData: app.iconData,
                selected: shouldPreCheck(bundleId: app.bundleId)
            )
        }
        return AllowlistViewModel(items: items.sorted(by: { $0.displayName < $1.displayName }))
    }

    var filteredItems: [AppItem] {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return items }
        return items.filter {
            $0.displayName.lowercased().contains(q) ||
            $0.bundleId.lowercased().contains(q)
        }
    }

    func toggle(_ item: AppItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].selected.toggle()
    }

    /// Bundle IDs that will be persisted on Done.
    func selectedBundleIds() -> Set<String> {
        Set(items.filter { $0.selected }.map { $0.bundleId })
    }

    /// Refreshes display name + icon for every tracked-app row whose
    /// `bundle_id` corresponds to an installed app on disk. Idempotent.
    /// Called at every launch so app renames / icon updates propagate
    /// without forcing the user back through onboarding.
    @MainActor
    static func refreshMetadata(in repo: TrackedAppRepository) {
        let scanned = scanApplications()
        let byBundleId = Dictionary(uniqueKeysWithValues: scanned.map { ($0.bundleId, $0) })
        do {
            for row in try repo.fetchAll() {
                guard let match = byBundleId[row.bundleId] else { continue }
                var updated = row
                var changed = false
                if updated.displayName != match.displayName {
                    updated.displayName = match.displayName
                    changed = true
                }
                if updated.appPath != match.path {
                    updated.appPath = match.path
                    changed = true
                }
                if let iconData = match.iconData, updated.iconData != iconData {
                    updated.iconData = iconData
                    changed = true
                }
                if changed { try repo.update(updated) }
            }
        } catch {
            Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "onboarding")
                .error("refreshMetadata failed: \(error.localizedDescription)")
        }
    }

    /// Persists selections to `tracked_apps`. Idempotent: existing rows are
    /// updated, new ones inserted. Apps that were previously tracked but
    /// are now unselected get their `enabled` flag flipped to false.
    func persist(to repo: TrackedAppRepository) throws {
        for item in items {
            if let existing = try repo.findByBundleId(item.bundleId) {
                var updated = existing
                updated.enabled = item.selected
                updated.appPath = item.path
                if let data = item.iconData { updated.iconData = data }
                updated.displayName = item.displayName
                try repo.update(updated)
            } else if item.selected {
                let new = TrackedApp(
                    bundleId: item.bundleId,
                    displayName: item.displayName,
                    appPath: item.path,
                    iconData: item.iconData,
                    enabled: true
                )
                try repo.insert(new)
            }
            // unselected + not in DB → skip
        }
    }

    // MARK: - Disk scan

    struct ScannedApp {
        let bundleId: String
        let displayName: String
        let path: String
        let iconData: Data?
    }

    static func scanApplications() -> [ScannedApp] {
        let fm = FileManager.default
        var roots: [URL] = [URL(fileURLWithPath: "/Applications")]
        if let home = fm.urls(for: .userDirectory, in: .userDomainMask).first {
            roots.append(home.appendingPathComponent("Applications"))
        } else {
            let homeApps = (NSHomeDirectory() as NSString).appendingPathComponent("Applications")
            roots.append(URL(fileURLWithPath: homeApps))
        }

        var results: [ScannedApp] = []
        var seen = Set<String>()
        for root in roots {
            guard let contents = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }
            for url in contents where url.pathExtension == "app" {
                guard let app = scanApp(at: url), !seen.contains(app.bundleId) else { continue }
                seen.insert(app.bundleId)
                results.append(app)
            }
        }
        return results
    }

    private static func scanApp(at url: URL) -> ScannedApp? {
        let bundle = Bundle(url: url)
        guard let bundleId = bundle?.bundleIdentifier else { return nil }
        // Prefer the .app filename — that's what users see in /Applications
        // and recognize. Microsoft sets VS Code's CFBundleDisplayName to
        // "Code", which is technically correct but visually confusing.
        let displayName: String = {
            let fileName = url.deletingPathExtension().lastPathComponent
            if !fileName.isEmpty { return fileName }
            if let name = bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String,
               !name.isEmpty { return name }
            if let name = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
               !name.isEmpty { return name }
            return bundleId
        }()
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        let iconData = pngData(from: icon)
        return ScannedApp(
            bundleId: bundleId,
            displayName: displayName,
            path: url.path,
            iconData: iconData
        )
    }

    private static func pngData(from image: NSImage) -> Data? {
        let targetSize = NSSize(width: 64, height: 64)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(targetSize.width),
            pixelsHigh: Int(targetSize.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep = rep else { return nil }
        rep.size = targetSize
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: targetSize))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
