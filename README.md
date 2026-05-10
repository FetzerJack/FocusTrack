# FocusTrack

A passive, lightweight macOS menu bar app that automatically tracks how much time you spend on specific projects across the apps you choose. Project identity is inferred from window titles using per-app parse rules — no manual timers, no clock-in / clock-out, just attribution that happens while you work.

![macOS](https://img.shields.io/badge/macOS-13.0+-blue?logo=apple)
![Swift](https://img.shields.io/badge/Swift-5.9-orange?logo=swift)
![License](https://img.shields.io/badge/License-MIT-green)

<p align="center">
  <img src="screenshots/popover.png" alt="FocusTrack popover" width="320">
</p>

## Features

- **Automatic project attribution** — windows like `FocusTrack — ContentView.swift` (Xcode) or `extension.ts — my-extension` (VS Code) are parsed into projects. Per-app regex rules out of the box; user-editable.
- **Allowlist of tracked apps** — only the apps you opt in to are watched. Window titles never leave the device.
- **Live menu-bar popover** — today's project breakdown, per-app split, status pill, 1Hz live refresh while open.
- **Main window** with three views: Summary, Timeline (Swift Charts), and an Unattributed inbox for quick bulk-assignment.
- **Smart idle handling** — configurable threshold; truncate-at-idle or include-with-accounting modes.
- **CSV export** — per-session and daily-rollup, with midnight pro-rating that crosses days correctly.
- **90-day rolling retention** — old sessions are pruned automatically.
- **Crash-resilient** — sessions left open by a crash or force-quit are reconciled on next launch at their last-known timestamp (max ~30s of data loss).
- **Local-only** — no network, no telemetry, no account.
- **LSUIElement** — lives in the menu bar, no Dock icon. Native AppKit + SwiftUI.

## Download

| Version | macOS | Download |
|---------|-------|----------|
| Latest  | 13.0+ | [**Download DMG**](https://github.com/FetzerJack/FocusTrack/releases/latest) |

See all versions on the [Releases](https://github.com/FetzerJack/FocusTrack/releases) page.

## Screenshots

| Popover | Main window | Timeline |
|---------|-------------|----------|
| ![Popover](screenshots/popover.png) | ![Summary](screenshots/summary.png) | ![Timeline](screenshots/timeline.png) |

## Installation

1. Download `FocusTrack.dmg` from [Releases](https://github.com/FetzerJack/FocusTrack/releases).
2. Open the DMG and drag FocusTrack to Applications.
3. Launch FocusTrack from Applications.
4. If macOS prompts about an unidentified developer, right-click the app → Open.
5. Walk through the four-step onboarding (welcome → allowlist → grant Accessibility access → done).

FocusTrack runs entirely from the menu bar after onboarding. Click the icon for today's breakdown; right-click for the full menu.

## How It Works

FocusTrack uses macOS Accessibility APIs to detect focus changes between windows in apps you've allowlisted, then writes a row to a local SQLite database for each focused interval.

- **Focus detection (hybrid)** — `NSWorkspace` activation notifications drive the primary path; per-app `AXObserver` subscriptions on `kAXFocusedWindowChangedNotification` and `kAXTitleChangedNotification` catch in-app window switches; a 5-second heartbeat fills any gaps where AX missed a fire.
- **Project resolution** — per-app `parse_rules` (NSRegularExpression-based) extract the project name from the window title; first matching rule wins. Five built-in rules ship for Xcode, VS Code, Premiere Pro, Figma, and JetBrains IDEs.
- **Idle handling** — `CGEventSource.secondsSinceLastEventType` polled every 30s. `truncate` mode closes the open session at the moment of the last input event; `include` mode accrues idle inside the session.
- **Storage** — SQLite via [GRDB.swift](https://github.com/groue/GRDB.swift). Database lives at `~/Library/Application Support/FocusTrack/focustrack.sqlite`.

## Privacy

FocusTrack runs entirely on your Mac. It never makes a network request, never reports telemetry, and never copies window titles or session data off-device. Window title contents are stored only in the local SQLite file you can inspect via Settings → Data → Reveal Database in Finder.

The Accessibility permission is required to read window titles; FocusTrack does not read keystrokes, clipboard contents, or the contents of windows.

## Building from Source

### Requirements
- macOS 13.0+ (Ventura)
- Xcode 26+

### Build
```bash
git clone https://github.com/FetzerJack/FocusTrack.git
cd FocusTrack
xcodebuild -scheme FocusTrack -configuration Release build
```

### Tests
Run from Xcode (⌘U) or:
```bash
xcodebuild -scheme FocusTrack -only-testing:FocusTrackTests \
  -destination 'platform=macOS' test
```

## Architecture

The app is structured as five focused subsystems wired together by `AppDelegate`:

| Subsystem | Responsibility |
|-----------|----------------|
| `FocusMonitor` | Detects focus changes via NSWorkspace + AX observers, with a heartbeat fallback. Emits `FocusEvent`s. |
| `SessionManager` | Transactionally closes the open session and opens a new one on each event. Owns idle-accumulator state. |
| `IdleMonitor` | Polls system input idle, applies the configured truncate / include behavior. Listens for sleep/wake. |
| `RulesEngine` | Pure (no DB) extractor: `(bundleId, title) → project name`. Per-app regex rules + a separator-based fallback. |
| `RetentionService` | Hourly hard-delete of sessions older than `retention_days` + VACUUM. |

The data model lives in five tables: `tracked_apps`, `parse_rules`, `projects`, `sessions`, `settings`. Soft-delete is reserved for user-initiated removal; retention purges are hard deletes.

## License

MIT License — see [LICENSE](LICENSE) for details.

---

Made with focus by [Jack Fetzer](https://github.com/FetzerJack)
