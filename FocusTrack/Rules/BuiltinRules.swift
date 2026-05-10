import Foundation

/// Pre-populated parse rules shipped with the app (`is_builtin = 1`).
///
/// IDs are stable so re-seeding is idempotent: `INSERT OR IGNORE` on the primary key
/// skips rules that already exist. If the user soft-deletes a builtin, we leave the
/// soft-deleted row in place and don't re-create it on next launch.
enum BuiltinRules {

    static let all: [ParseRule] = [
        ParseRule(
            id: "BUILTIN-0000-0000-0000-000000000001",
            bundleId: "com.apple.dt.Xcode",
            name: "Xcode default",
            titleRegex: #"^(.+?)\s*[—–-]\s*(.+)$"#,
            projectCaptureGroup: 2,
            priority: 0,
            isBuiltin: true
        ),
        ParseRule(
            id: "BUILTIN-0000-0000-0000-000000000002",
            bundleId: "com.microsoft.VSCode",
            name: "VS Code workspace",
            titleRegex: #"^(?:●\s*)?(.+?)\s*[—–-]\s*(.+?)\s*[—–-]\s*Visual Studio Code$"#,
            projectCaptureGroup: 2,
            priority: 0,
            isBuiltin: true
        ),
        ParseRule(
            id: "BUILTIN-0000-0000-0000-000000000003",
            bundleId: "com.adobe.PremierePro.13",
            bundleIdPattern: "com.adobe.PremierePro.*",
            name: "Premiere Pro project",
            titleRegex: #"^Adobe Premiere Pro\s+\d+\s*[—–-]\s*(.+?\.prproj)$"#,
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
    ]
}
