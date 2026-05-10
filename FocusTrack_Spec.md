# FocusTrack — Technical Specification (MVP)

> **Working name:** FocusTrack. Replace throughout if you pick a different brand.
>
> **Purpose of this document:** Hand-off spec for Claude Code to implement the v1 MVP. Decisions are pinned where decided; explicit cut-line at the bottom.

---

## 1. Product overview

A passive, lightweight macOS menu bar app that automatically tracks how much time the user spends on specific projects across an allowlisted set of applications. Project identity is inferred from window titles using per-app parse rules.

**Primary goal:** zero-friction time attribution to projects without manual timers.

**MVP user flow:**
1. User installs the app, grants Accessibility permission via guided onboarding.
2. User adds applications to an allowlist (e.g., Premiere Pro, Xcode, VS Code).
3. App runs in the background. Menu bar icon shows active vs. inactive state.
4. User clicks the menu bar icon to see today's project breakdown in a popover.
5. User opens the main window for daily/weekly/monthly views, timeline drill-down, and to assign unattributed sessions to projects.
6. User can export ranges as CSV (per-session and daily rollup).

### In scope (MVP)
- Local-only, single-user, no auth, no cloud sync.
- Self-tracking only (no manager/team views).
- Allowlist of tracked applications, sourced from `/Applications`.
- Window-title-based project inference with per-app rules + fallback parser.
- Hybrid focus tracking: AX-event-driven with a periodic heartbeat.
- Configurable idle detection with two handling modes (truncate / include).
- Menu bar status item with active/inactive icon states + popover summary.
- Main window with Summary, Timeline, and Unattributed Inbox views.
- CSV export (per-session + daily rollup).
- 90-day rolling retention.

### Out of scope (explicitly deferred)
- Backend / cloud sync / multi-device.
- Team or manager-facing views.
- Browser URL/tab tracking (Chrome/Safari extensions).
- iOS/iPadOS companion.
- Sub-project granularity (file-level within a project).
- AI-based auto-categorization.
- PDF export (stretch goal — see §10).
- Mac App Store distribution.
- Localization (English only for MVP).

---

## 2. Tech stack & build targets

| Layer | Choice |
|-------|--------|
| Language | Swift 5.9+ |
| Min macOS | macOS 13.0 (Ventura) |
| UI — main window & popover | SwiftUI |
| UI — menu bar status item | AppKit (`NSStatusBar` / `NSStatusItem`) |
| Charts | Swift Charts (`import Charts`) |
| Window/AX access | Hand-rolled AX wrapper (see §5.1); evaluate AXSwift if it accelerates dev |
| Persistence | SQLite via [GRDB.swift](https://github.com/groue/GRDB.swift) (latest 6.x) |
| Logging | `os.Logger` (unified logging) |
| Build system | Xcode project, Swift Package Manager for deps |
| Distribution | Notarized DMG, Developer ID signed |
| Auto-update (post-MVP) | Sparkle 2.x — wire in scaffolding now, defer release feed |

**Why no MenuBarExtra:** SwiftUI's `MenuBarExtra` (macOS 13+) has had real bugs around popover sizing and lifecycle. AppKit `NSStatusItem` hosting a SwiftUI popover via `NSPopover` is the more battle-tested pattern.

---

## 3. High-level architecture

```
┌─────────────────────────────────────────────────────────┐
│  AppDelegate                                            │
│   ├─ PermissionsManager       (AX permission state)     │
│   ├─ FocusMonitor             (AX subscriptions)        │
│   ├─ IdleMonitor              (CGEventSource polling)   │
│   ├─ SessionManager           (open/close session rows) │
│   ├─ RulesEngine              (title → project name)    │
│   ├─ DatabaseManager          (GRDB pool + migrations)  │
│   ├─ RetentionService         (90-day cleanup, daily)   │
│   ├─ StatusItemController     (menu bar icon + popover) │
│   └─ MainWindowController     (lazy main window)        │
└─────────────────────────────────────────────────────────┘
```

**Event flow:**
1. `FocusMonitor` detects focus change → emits `FocusEvent { app, windowTitle, timestamp }`.
2. `SessionManager` receives event → closes any open session (`ended_at = now`) → asks `RulesEngine` to parse `windowTitle` → resolves/creates `Project` → opens new session row.
3. `IdleMonitor` polls every 30s; if elapsed input idle exceeds threshold and there's an open session, applies configured idle behavior.
4. UI observes DB via GRDB's `ValueObservation` for live updates.

---

## 4. Data model

All primary keys are UUIDs (stored as TEXT). All rows have `created_at`, `updated_at`, and `deleted_at` (nullable, soft delete) for future sync compatibility.

### `tracked_apps`
The allowlist.

| Column | Type | Notes |
|---|---|---|
| `id` | TEXT (UUID) | PK |
| `bundle_id` | TEXT UNIQUE NOT NULL | e.g. `com.apple.dt.Xcode` |
| `display_name` | TEXT NOT NULL | e.g. `Xcode` |
| `app_path` | TEXT | e.g. `/Applications/Xcode.app` |
| `icon_data` | BLOB | Cached PNG of app icon, 64×64 |
| `enabled` | INTEGER NOT NULL DEFAULT 1 | Soft-disable without removing |
| `created_at` | TEXT NOT NULL | ISO8601 |
| `updated_at` | TEXT NOT NULL | |
| `deleted_at` | TEXT | |

### `parse_rules`
Per-app title parsing rules. Multiple rules per app allowed; first match wins, ordered by `priority`.

| Column | Type | Notes |
|---|---|---|
| `id` | TEXT (UUID) | PK |
| `bundle_id` | TEXT NOT NULL | Foreign key to `tracked_apps.bundle_id` |
| `name` | TEXT NOT NULL | Human-readable label |
| `title_regex` | TEXT NOT NULL | NSRegularExpression-compatible pattern |
| `project_capture_group` | INTEGER NOT NULL | Which capture group becomes project name |
| `priority` | INTEGER NOT NULL DEFAULT 0 | Lower runs first |
| `is_builtin` | INTEGER NOT NULL DEFAULT 0 | True for shipped defaults |
| `created_at` / `updated_at` / `deleted_at` | | |

### `projects`
Auto-created on first detection of a new project name. User can rename, recolor, or merge.

| Column | Type | Notes |
|---|---|---|
| `id` | TEXT (UUID) | PK |
| `name` | TEXT NOT NULL | Unique per non-archived |
| `color_hex` | TEXT NOT NULL | Auto-assigned from palette on create |
| `archived` | INTEGER NOT NULL DEFAULT 0 | |
| `created_at` / `updated_at` / `deleted_at` | | |

### `sessions`
The atomic time records. One row per contiguous focus on a single window.

| Column | Type | Notes |
|---|---|---|
| `id` | TEXT (UUID) | PK |
| `bundle_id` | TEXT NOT NULL | App that was focused |
| `window_title` | TEXT | Raw title at session start (may be empty) |
| `project_id` | TEXT | NULL = unattributed, FK to `projects.id` |
| `started_at` | TEXT NOT NULL | ISO8601 |
| `ended_at` | TEXT | NULL = currently open session |
| `idle_seconds` | INTEGER NOT NULL DEFAULT 0 | Cumulative idle within session |
| `was_idle_truncated` | INTEGER NOT NULL DEFAULT 0 | True if session ended due to idle timeout |
| `created_at` / `updated_at` / `deleted_at` | | |

**Invariant:** at most one row with `ended_at IS NULL` at any time. Enforce in `SessionManager`.

### `settings`
Single-row key-value-ish config. Use a typed wrapper.

| Key | Type | Default | Notes |
|---|---|---|---|
| `idle_timeout_minutes` | INTEGER | 5 | Configurable in Settings UI |
| `idle_handling_mode` | TEXT | `truncate` | `truncate` or `include` |
| `heartbeat_interval_seconds` | INTEGER | 5 | AX sanity-check interval |
| `retention_days` | INTEGER | 90 | |
| `launch_at_login` | INTEGER | 1 | |
| `show_seconds_in_summaries` | INTEGER | 0 | |

### Indices
```sql
CREATE INDEX idx_sessions_started_at ON sessions(started_at);
CREATE INDEX idx_sessions_ended_at ON sessions(ended_at);
CREATE INDEX idx_sessions_project_id ON sessions(project_id);
CREATE INDEX idx_sessions_bundle_id ON sessions(bundle_id);
CREATE INDEX idx_parse_rules_bundle ON parse_rules(bundle_id, priority);
```

---

## 5. Core subsystems

### 5.1 FocusMonitor

**Responsibility:** detect when the user's focus changes between windows in allowlisted apps.

**Approach (hybrid):**
1. **Event-driven (primary):**
   - Subscribe to `NSWorkspace.shared.notificationCenter` for `didActivateApplicationNotification`.
   - On app activation, check allowlist. If allowed, install AX observer on the app's `AXUIElement` for `kAXFocusedWindowChangedNotification` and `kAXTitleChangedNotification`.
   - On any of these, read the current focused window's `AXTitle` and emit a `FocusEvent`.
2. **Heartbeat (sanity check):**
   - Every `heartbeat_interval_seconds` (default 5s), poll the frontmost app + focused window title and emit a `FocusEvent` if it differs from the last seen state. This catches missed AX notifications, which empirically happen.

**De-duplication:** suppress events where `(bundle_id, window_title)` matches the currently-open session — they're noise.

**Permission gate:** if AX permission is revoked, stop tracking, mark any open session as ended, surface a banner in the main window. Re-arm when permission is restored.

**Pseudocode skeleton:**
```swift
final class FocusMonitor {
    private var appObservers: [pid_t: AXObserver] = [:]
    let onFocusChange: (FocusEvent) -> Void
    
    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, ...
        ) { [weak self] note in
            self?.handleAppActivation(note)
        }
        startHeartbeat()
    }
    
    private func handleAppActivation(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              isAllowlisted(app.bundleIdentifier),
              let pid = app.processIdentifier else { return }
        installObserver(for: pid)
        emitCurrentFocus(for: app)
    }
    // ...
}
```

**Known macOS gotchas:**
- `AXUIElementCreateApplication(pid)` needs the AX trust check (`AXIsProcessTrustedWithOptions`) before working.
- Some apps (Electron, Java Swing) populate AX inconsistently. Document in known limitations; the heartbeat fallback handles most cases.
- Apps that change titles on document save (VS Code unsaved indicator `●`) cause spurious title-changed events. Strip leading bullet/dot characters before comparison.

### 5.2 SessionManager

**Responsibility:** transactionally close the open session and open a new one on each `FocusEvent`.

**Logic:**
```
on FocusEvent(bundle_id, title, ts):
    db.transaction:
        if exists openSession (ended_at IS NULL):
            if openSession.bundle_id == bundle_id and openSession.window_title == title:
                return  // duplicate, ignore
            openSession.ended_at = ts
            openSession.updated_at = ts
        project_id = RulesEngine.resolve(bundle_id, title)
        insert new session (bundle_id, title, project_id, started_at = ts)
```

**On app shutdown:** finalize any open session with `ended_at = now`.

**On AX permission revocation:** finalize open session, stop tracking.

### 5.3 IdleMonitor

**Responsibility:** detect user inactivity and apply configured handling.

**Approach:** poll `CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .any)` every 30 seconds.

**Logic:**
```
every 30s:
    idleSeconds = CGEventSource.secondsSinceLastEventType(...)
    threshold = settings.idle_timeout_minutes * 60
    
    if idleSeconds >= threshold:
        if openSession exists and !openSession.markedIdle:
            idleStartTime = now - idleSeconds
            switch settings.idle_handling_mode:
                case .truncate:
                    openSession.ended_at = idleStartTime
                    openSession.was_idle_truncated = true
                    // No new session opens until next FocusEvent
                case .include:
                    // Session keeps running, but accumulate idle_seconds
                    openSession.idle_seconds += (now - lastIdleCheck)
                    openSession.markedIdle = true  // in-memory flag
    else:
        if openSession?.markedIdle == true:
            // user returned
            openSession.markedIdle = false
            // for `include` mode: continue accruing
            // for `truncate` mode: handled by next FocusEvent
```

**Edge cases:**
- Lid close / sleep / lock screen: treat as idle. Listen for `NSWorkspace.willSleepNotification` to immediately finalize behavior per mode.
- "Asks Mac to stay awake" apps (videoconferencing): we don't try to detect this in MVP — input idleness is the signal.

### 5.4 RulesEngine

**Responsibility:** parse `(bundle_id, window_title)` → project name string, or `nil` (→ unattributed).

**Algorithm:**
1. Fetch active `parse_rules` for `bundle_id`, ordered by `priority` ascending.
2. For each rule, run `title_regex` against `window_title`.
3. First match: extract `project_capture_group`, trim whitespace. If non-empty, return.
4. If no rule matches and no fallback configured, return `nil`.
5. **Generic fallback parser** (run only if no per-app rule matched): split on common separators (`—`, `–`, ` - `, ` | `, ` :: `), examine segments, prefer ones containing path-like tokens or known file extensions. If nothing reasonable, return `nil`.

**Project resolution after parsing:**
- Look up active project by case-insensitive name match.
- If none, create new `projects` row with auto-assigned color from a 12-color palette (round-robin or hash-based).

### 5.5 PermissionsManager + Onboarding

**First-run flow:**
1. Welcome screen — short pitch, one Continue button.
2. Allowlist screen — show installed apps from `/Applications`, user multi-selects. Common ones (Xcode, VS Code, Premiere Pro, Figma) pre-checked if installed.
3. Accessibility permission screen — explain why, big "Open System Settings" button calling:
   ```swift
   NSWorkspace.shared.open(URL(string:
     "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
   ```
   Poll `AXIsProcessTrusted()` every 1s while window is foreground; advance automatically when granted.
4. Done — "FocusTrack is now running. Click the menu bar icon any time."

**Mid-session permission revocation:**
- `FocusMonitor` detects AX failure, posts notification.
- Main window shows a persistent red banner: "Accessibility permission revoked. Tracking is paused."
- Menu bar icon switches to a third "error" state.

---

## 6. UI specification

### 6.1 Menu bar status item

**Three icon states:**
- **Idle/inactive:** outline-style icon, no fill. (User is not in an allowlisted app, OR is idle, OR no open session.)
- **Active:** filled icon with a small accent dot in the corner. (User is in an allowlisted app and a session is open.)
- **Error:** icon with a warning badge. (AX permission missing or revoked.)

Use SF Symbols templates so the icon respects light/dark menu bar automatically. Suggested glyphs: `clock` (inactive), `clock.fill` with a `circle.fill` overlay (active), `exclamationmark.triangle.fill` (error).

**Click behavior:** left-click toggles popover. Right-click (or option-click) opens a small NSMenu with: Open Main Window, Settings, Pause Tracking, Quit.

**Popover layout** (~320pt wide, height fits content):

```
┌────────────────────────────────────────┐
│ Today                          ●Active │
│ 4h 12m tracked                         │
├────────────────────────────────────────┤
│ ▓▓▓▓▓▓▓▓░░░░░░░░░░░░░░░░░░░░░░░░░░░░░ │  (stacked bar, project colors)
├────────────────────────────────────────┤
│ ● ProjectA              2h 18m   55%   │
│ ● ProjectB              1h 04m   25%   │
│ ● ProjectC                42m    17%   │
│ ○ Unattributed              8m    3%   │
├────────────────────────────────────────┤
│ [Open Main Window]    [Settings]       │
└────────────────────────────────────────┘
```

No live-updating timer for the current session (per spec). The popover refreshes on open and via `ValueObservation` while visible.

### 6.2 Main window

**Sidebar (NSSplitView left pane):**
- Date range picker at top: Today / Yesterday / This Week / Last 7 Days / This Month / Custom…
- Tabs: **Summary**, **Timeline**, **Unattributed**.
- "Projects" section listing projects in selected range with their color swatch and total time. Click a project to filter all views.

**Summary view:**
- Top: total tracked time for range, number of projects, number of sessions.
- Project list: each row = color swatch, name, bar showing relative share, hh:mm, percentage. Sort by time desc by default.
- Per-app breakdown card: same shape but grouped by `bundle_id`.

**Timeline view:**
- Horizontal time axis (one row per day in range, or one row total if range is 1 day).
- Each session = colored block on the row (project color, opacity 100%; unattributed = gray hatched pattern).
- Hover: tooltip with project, app, window title, start time, duration.
- Click block: detail sheet with reassign-project dropdown, delete-session button.
- Use Swift Charts (`Chart` with `BarMark` x: time range, y: day) for this.

**Unattributed view:**
- Table of sessions where `project_id IS NULL`, newest first.
- Columns: Date/Time, Duration, App, Window Title, [Assign Project ▾].
- Inline assignment: pick existing or type to create new. Bulk-select with shift-click for batch assign.

### 6.3 Settings (separate window or sheet)

Tabs:
- **General:** launch at login, retention days (locked at 90 for MVP, shown disabled), idle timeout (slider 1–30 min), idle handling mode (radio: Truncate session at idle / Include idle time in session).
- **Tracked Apps:** list of allowlisted apps with enable toggle and remove button. "+ Add App…" opens an `NSOpenPanel` scoped to `/Applications`.
- **Parse Rules:** list grouped by app. Each rule shows name, regex, capture group. Edit/delete buttons. "+ New Rule" opens a sheet with a regex tester (paste a sample title, see what captures).
- **Projects:** list of all projects (incl. archived). Rename, recolor, archive, merge-into-other.
- **Data:** export buttons (Per-Session CSV, Daily Rollup CSV, PDF Report — stretch). "Reveal Database in Finder". "Erase All Data" (with confirmation).
- **About:** version, link to website, acknowledgements.

---

## 7. Initial bundled parse rules

Ship these rules pre-populated in the DB on first launch (`is_builtin = 1`):

```json
[
  {
    "bundle_id": "com.apple.dt.Xcode",
    "name": "Xcode default",
    "title_regex": "^(.+?)\\s*[—–-]\\s*(.+)$",
    "project_capture_group": 2,
    "priority": 0
  },
  {
    "bundle_id": "com.microsoft.VSCode",
    "name": "VS Code workspace",
    "title_regex": "^(?:●\\s*)?(.+?)\\s*[—–-]\\s*(.+?)\\s*[—–-]\\s*Visual Studio Code$",
    "project_capture_group": 2,
    "priority": 0
  },
  {
    "bundle_id": "com.adobe.PremierePro.13",
    "name": "Premiere Pro project",
    "title_regex": "^Adobe Premiere Pro\\s+\\d+\\s*[—–-]\\s*(.+?\\.prproj)$",
    "project_capture_group": 1,
    "priority": 0
  },
  {
    "bundle_id": "com.figma.Desktop",
    "name": "Figma file",
    "title_regex": "^(.+?)\\s+[–—-]\\s+Figma$",
    "project_capture_group": 1,
    "priority": 0
  },
  {
    "bundle_id": "com.jetbrains.intellij",
    "name": "JetBrains IDE project",
    "title_regex": "^(.+?)\\s*[\\[\\(]([^\\]\\)]+)[\\]\\)]",
    "project_capture_group": 1,
    "priority": 0
  }
]
```

Treat this list as a starting point. The Premiere bundle ID (`com.adobe.PremierePro.13`) versions with each release; either use a glob match against `com.adobe.PremierePro.*` or store a normalized "app family" alongside `bundle_id`. **Recommendation:** add a `bundle_id_pattern` column for glob matching (NEW column on `parse_rules`), evaluated when `bundle_id` exact match fails.

---

## 8. Data export

### 8.1 Per-session CSV

Filename: `focustrack_sessions_<startdate>_<enddate>.csv`

Columns (header row required):
```
date,project,app,window_title,started_at,ended_at,duration_seconds,idle_seconds,was_idle_truncated
```

- `date` = local date of `started_at` (YYYY-MM-DD).
- `started_at` / `ended_at` = ISO8601 with local timezone.
- `duration_seconds` = `ended_at - started_at` (excludes idle if `truncate` mode; total wall time if `include` mode).
- `was_idle_truncated` = `true` / `false`.

Quote any field containing comma, newline, or quote. Escape internal quotes by doubling.

### 8.2 Daily rollup CSV

Filename: `focustrack_daily_<startdate>_<enddate>.csv`

One row per `(date, project)` pair. Skip pairs with zero sessions.

```
date,project,total_seconds,session_count,apps_used
```

- `apps_used` = pipe-separated list of distinct app display names, e.g. `Xcode|VS Code`.

### 8.3 PDF (stretch — defer if MVP runs long)

Single-day or weekly report PDF using a SwiftUI view rendered via `ImageRenderer` (macOS 13+). Defer; CSV is the must-ship.

---

## 9. Project file structure

```
FocusTrack/
├── FocusTrack.xcodeproj
├── FocusTrack/
│   ├── App/
│   │   ├── FocusTrackApp.swift           // @main entry
│   │   ├── AppDelegate.swift
│   │   └── Info.plist
│   ├── Permissions/
│   │   └── PermissionsManager.swift
│   ├── Tracking/
│   │   ├── FocusMonitor.swift
│   │   ├── FocusEvent.swift
│   │   ├── AXBridge.swift                // AX C-API Swift wrapper
│   │   ├── IdleMonitor.swift
│   │   └── SessionManager.swift
│   ├── Rules/
│   │   ├── RulesEngine.swift
│   │   ├── ParseRule.swift
│   │   ├── BuiltinRules.swift            // Initial seed data
│   │   └── FallbackParser.swift
│   ├── Database/
│   │   ├── DatabaseManager.swift         // GRDB DatabaseQueue/Pool
│   │   ├── Migrations.swift              // Versioned migrator
│   │   ├── Models/
│   │   │   ├── Session.swift
│   │   │   ├── Project.swift
│   │   │   ├── TrackedApp.swift
│   │   │   ├── ParseRule.swift
│   │   │   └── AppSettings.swift
│   │   └── Repositories/
│   │       ├── SessionRepository.swift
│   │       ├── ProjectRepository.swift
│   │       └── ...
│   ├── Retention/
│   │   └── RetentionService.swift
│   ├── UI/
│   │   ├── StatusItem/
│   │   │   ├── StatusItemController.swift
│   │   │   ├── StatusItemIcon.swift
│   │   │   └── PopoverContentView.swift
│   │   ├── MainWindow/
│   │   │   ├── MainWindowController.swift
│   │   │   ├── SummaryView.swift
│   │   │   ├── TimelineView.swift
│   │   │   ├── UnattributedView.swift
│   │   │   └── SidebarView.swift
│   │   ├── Onboarding/
│   │   │   ├── OnboardingWindow.swift
│   │   │   └── (one view per step)
│   │   ├── Settings/
│   │   │   └── (one view per tab)
│   │   └── Shared/
│   │       ├── ProjectColorPalette.swift
│   │       ├── DurationFormatter.swift
│   │       └── DateRangePicker.swift
│   ├── Export/
│   │   ├── SessionCSVExporter.swift
│   │   └── DailyRollupCSVExporter.swift
│   └── Resources/
│       ├── Assets.xcassets
│       └── Localizable.strings (en)
└── FocusTrackTests/
    ├── RulesEngineTests.swift
    ├── SessionManagerTests.swift
    ├── IdleMonitorTests.swift
    └── ParseRuleTests.swift
```

---

## 10. Build, signing, distribution

- **Code signing:** Developer ID Application certificate (not App Store).
- **Hardened runtime:** required for notarization. Enable.
- **Entitlements:** none beyond the defaults — Accessibility is granted by user, not via entitlement. **Do not** add `com.apple.security.app-sandbox` (would break AX usage of other apps).
- **Notarization:** `xcrun notarytool submit` in the build pipeline.
- **Distribution:** stapled DMG built with `create-dmg` or similar.
- **Auto-update:** Sparkle 2.x scaffolded but disabled in v1; appcast wiring deferred.

---

## 11. MVP cut line — what ships in v1

**Must ship:**
- All of §5 (FocusMonitor, SessionManager, IdleMonitor, RulesEngine, Permissions/Onboarding).
- All of §6 (status item, main window with all 3 views, settings).
- Per-session CSV + Daily rollup CSV export.
- 5 bundled parse rules.
- 90-day retention service.
- Notarized DMG.

**Nice-to-have (cut if needed):**
- Regex tester sheet in Parse Rules settings.
- Bulk reassignment in Unattributed view.
- Per-app breakdown card on Summary.
- Sleep/wake notification handling (vs. relying on idle timeout).

**Explicitly post-MVP:**
- PDF export.
- Sparkle auto-update feed.
- Browser tab/URL tracking.
- Sub-project / per-file attribution.
- Cloud sync, multi-device, team views.

---

## 12. Known risks & open considerations

1. **Electron apps and AX.** VS Code, Slack, Figma desktop, Notion all use Electron. Title detection generally works but window-changed events can be flaky. The 5-second heartbeat is the safety net. Worth a manual smoke test per app early.
2. **Premiere Pro bundle ID versioning.** Add `bundle_id_pattern` glob matching (see §7) before shipping.
3. **Multiple Spaces.** Switching Spaces fires `didActivateApplicationNotification` for the newly-foregrounded app — should work without special handling but verify.
4. **Title PII.** Window titles can contain confidential filenames, customer names, etc. Even though storage is local, plan to add a "redact title patterns" feature post-MVP. For now, document in privacy copy.
5. **Idle handling in `include` mode and the heartbeat.** When idle is `include`, the heartbeat will still fire and (correctly) not change the open session. Verify `idle_seconds` accumulation logic doesn't double-count.
6. **Database location.** Default to `~/Library/Application Support/FocusTrack/focustrack.sqlite`. Settings should expose a "Reveal in Finder" button.
7. **First-time AX prompt timing.** `AXIsProcessTrustedWithOptions(prompt: true)` must be called from a foreground app; calling it from a background helper won't show the prompt. Onboarding window is the right context.

---

## 13. Acceptance criteria (smoke test for v1)

1. Fresh install on macOS 13+ → onboarding completes → AX granted → app icon appears in menu bar (inactive state).
2. User adds Xcode to allowlist. Opens an Xcode project. Within 10 seconds, status icon flips to active and a session row exists in DB with non-null `project_id`.
3. User switches to a non-allowlisted app (e.g. Mail) → previous session closes (`ended_at` set), no new session opens.
4. User returns to Xcode → new session opens with same `project_id`.
5. User idles 6 minutes (with default 5-min timeout, truncate mode) → previous session ends with `was_idle_truncated = 1` and `ended_at` ≈ time of last input + 5 min.
6. User opens main window → Summary view shows projects with non-zero time, Timeline view shows colored blocks at correct times, Unattributed view shows any sessions with NULL project.
7. User exports per-session CSV → opens in Numbers/Excel, columns parse correctly, durations sum to expected totals.
8. App quit and relaunched → in-progress session was finalized, retention service runs, deletes any sessions older than 90 days on schedule.
9. User revokes AX permission → tracking stops, banner appears, status icon shows error state.
