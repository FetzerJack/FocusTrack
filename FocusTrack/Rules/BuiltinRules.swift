import Foundation

/// Pre-populated parse rules shipped with the app (`is_builtin = 1`).
///
/// IDs are stable so re-seeding is idempotent: `INSERT OR IGNORE` on the primary key
/// skips rules that already exist. If the user soft-deletes a builtin, we leave the
/// soft-deleted row in place and don't re-create it on next launch.
enum BuiltinRules {

    static let all: [ParseRule] = [
        // Xcode 14+ on macOS shows "PROJECT — FILE" (project first).
        // Separator must be whitespace-padded so a hyphen inside a
        // filename ("FocusTrack-Beta") does not get treated as a split.
        ParseRule(
            id: "BUILTIN-0000-0000-0000-000000000001",
            bundleId: "com.apple.dt.Xcode",
            name: "Xcode default",
            titleRegex: #"^(.+?)\s+[—–-]\s+(.+)$"#,
            projectCaptureGroup: 1,
            priority: 0,
            isBuiltin: true
        ),
        // VS Code on macOS shows "FILE — FOLDER" (file first), with the
        // "— Visual Studio Code" suffix dropped on macOS Sonoma+. The
        // suffix is matched optionally so older macOS still works.
        // Whitespace-padded separators avoid splitting on the hyphen
        // inside "next-env.d.ts".
        ParseRule(
            id: "BUILTIN-0000-0000-0000-000000000002",
            bundleId: "com.microsoft.VSCode",
            name: "VS Code workspace",
            titleRegex: #"^(?:●\s*)?(.+?)\s+[—–-]\s+(.+?)(?:\s+[—–-]\s+Visual Studio Code)?$"#,
            projectCaptureGroup: 2,
            priority: 0,
            isBuiltin: true
        ),
        ParseRule(
            id: "BUILTIN-0000-0000-0000-000000000003",
            bundleId: "com.adobe.PremierePro.13",
            bundleIdPattern: "com.adobe.PremierePro.*",
            name: "Premiere Pro project",
            titleRegex: #"^Adobe Premiere Pro\s+\d+\s+[—–-]\s+(.+?\.prproj)$"#,
            projectCaptureGroup: 1,
            priority: 0,
            isBuiltin: true
        ),
        ParseRule(
            id: "BUILTIN-0000-0000-0000-000000000004",
            bundleId: "com.figma.Desktop",
            name: "Figma file",
            titleRegex: #"^(.+?)\s+[–—-]\s+Figma$"#,
            projectCaptureGroup: 1,
            priority: 0,
            isBuiltin: true
        ),
        ParseRule(
            id: "BUILTIN-0000-0000-0000-000000000005",
            bundleId: "com.jetbrains.intellij",
            name: "JetBrains IDE project",
            titleRegex: #"^(.+?)\s*[\[\(]([^\]\)]+)[\]\)]"#,
            projectCaptureGroup: 1,
            priority: 0,
            isBuiltin: true
        ),
        // Standalone-project fallbacks: when the editor shows just the
        // project/folder name (no file segment). Lower priority so the
        // primary rule always tries first.
        ParseRule(
            id: "BUILTIN-0000-0000-0000-000000000006",
            bundleId: "com.apple.dt.Xcode",
            name: "Xcode standalone project",
            titleRegex: #"^([^—–\-]+)$"#,
            projectCaptureGroup: 1,
            priority: 10,
            isBuiltin: true
        ),
        ParseRule(
            id: "BUILTIN-0000-0000-0000-000000000007",
            bundleId: "com.microsoft.VSCode",
            name: "VS Code standalone folder",
            titleRegex: #"^(?:●\s*)?([^—–\-]+)$"#,
            projectCaptureGroup: 1,
            priority: 10,
            isBuiltin: true
        ),
    ]
}
