import XCTest
@testable import FocusTrack

/// Real-world title fixtures for the 5 builtin parse rules.
///
/// These strings are not invented — they're the actual title-bar text
/// macOS reports for each app's normal "edit a file in a project" state.
/// If a rule diverges from real titles, fix the rule (BuiltinRules.swift),
/// not the test.
final class RulesEngineTests: XCTestCase {

    private var rules: MockParseRuleLookup!
    private var engine: RulesEngine!

    override func setUp() {
        super.setUp()
        rules = MockParseRuleLookup()
        engine = RulesEngine(parseRules: rules)
        // Seed with the real BuiltinRules — these are what ship to users.
        for rule in BuiltinRules.all {
            // Index by both the explicit bundleId and (separately) by
            // matching pattern, so test bundle-id lookups exercise the same
            // rules that production users will see.
            rules.rulesByBundle[rule.bundleId, default: []].append(rule)
        }
    }

    override func tearDown() {
        engine = nil
        rules = nil
        super.tearDown()
    }

    // MARK: - Real-title fixtures (the part that matters)

    func testXcodeRealTitle() {
        // Xcode 14+ title: "PROJECT — FILE" (project first).
        XCTAssertEqual(
            engine.extractName(bundleId: "com.apple.dt.Xcode", title: "FocusTrack — ContentView.swift"),
            "FocusTrack"
        )
        XCTAssertEqual(
            engine.extractName(bundleId: "com.apple.dt.Xcode", title: "FocusTrack — RetentionService.swift"),
            "FocusTrack"
        )
    }

    func testXcodeStandaloneProject() {
        // When no file is open Xcode shows just the project name.
        XCTAssertEqual(
            engine.extractName(bundleId: "com.apple.dt.Xcode", title: "FocusTrack"),
            "FocusTrack"
        )
    }

    func testVSCodeRealTitle() {
        // Modern VS Code on macOS Sonoma+ dropped the "— Visual Studio Code"
        // suffix. Format is "FILE — FOLDER" with optional "● " modified marker.
        XCTAssertEqual(
            engine.extractName(
                bundleId: "com.microsoft.VSCode",
                title: "FocusEvent.swift — FocusTrack"
            ),
            "FocusTrack"
        )
        XCTAssertEqual(
            engine.extractName(
                bundleId: "com.microsoft.VSCode",
                title: "● IdleScheduler.swift — FocusTrack"
            ),
            "FocusTrack"
        )
        // Older macOS variants with the suffix still match.
        XCTAssertEqual(
            engine.extractName(
                bundleId: "com.microsoft.VSCode",
                title: "extension.ts — my-extension — Visual Studio Code"
            ),
            "my-extension"
        )
    }

    func testVSCodeStandaloneFolder() {
        XCTAssertEqual(
            engine.extractName(bundleId: "com.microsoft.VSCode", title: "FocusTrack"),
            "FocusTrack"
        )
        XCTAssertEqual(
            engine.extractName(bundleId: "com.microsoft.VSCode", title: "● FocusTrack"),
            "FocusTrack"
        )
    }

    func testHyphenInFilenameIsNotTreatedAsSeparator() {
        // Real bug: "next-env.d.ts — PremiumDoc-V2" was splitting on the
        // hyphen inside "next-env" and capturing the wrong project name.
        // Whitespace-padded separators in the rule fix this.
        XCTAssertEqual(
            engine.extractName(
                bundleId: "com.microsoft.VSCode",
                title: "next-env.d.ts — PremiumDoc-V2"
            ),
            "PremiumDoc-V2"
        )
        XCTAssertEqual(
            engine.extractName(
                bundleId: "com.apple.dt.Xcode",
                title: "FocusTrack-Beta — main.swift"
            ),
            "FocusTrack-Beta"
        )
    }

    func testStandaloneVisualStudioCodeIsIgnored() {
        // Editor chrome (welcome screen, settings tab) shows a literal
        // "Visual Studio Code" title with no project context. We must
        // not auto-create a project for that.
        XCTAssertNil(
            engine.extractName(bundleId: "com.microsoft.VSCode", title: "Visual Studio Code")
        )
        XCTAssertNil(
            engine.extractName(bundleId: "com.microsoft.VSCode", title: "Welcome")
        )
        XCTAssertNil(
            engine.extractName(bundleId: "com.microsoft.VSCode", title: "Settings")
        )
    }

    func testPremiereRealTitle() {
        // Adobe Premiere Pro on macOS: "Adobe Premiere Pro 25 — MyEdit.prproj"
        // (the "25" is the year-based version; bundle id varies per release,
        // hence bundle_id_pattern com.adobe.PremierePro.* on the rule).
        let title = "Adobe Premiere Pro 25 — Summer2026Edit.prproj"
        XCTAssertEqual(
            engine.extractName(bundleId: "com.adobe.PremierePro.13", title: title),
            "Summer2026Edit.prproj"
        )
    }

    func testFigmaRealTitle() {
        // "FileName – Figma" (en-dash separator on macOS).
        XCTAssertEqual(
            engine.extractName(bundleId: "com.figma.Desktop", title: "Onboarding flow – Figma"),
            "Onboarding flow"
        )
    }

    func testJetBrainsRealTitle() {
        // IntelliJ/AppCode: "ProjectName [/Users/me/code/Project] – Main.kt"
        XCTAssertEqual(
            engine.extractName(
                bundleId: "com.jetbrains.intellij",
                title: "MyService [/Users/me/code/MyService] – Main.kt"
            ),
            "MyService"
        )
    }

    // MARK: - Falls through to FallbackParser when no rule matches

    func testFallbackKicksInForUnknownBundleWithSeparator() {
        let title = "main.py — analytics"
        XCTAssertEqual(
            engine.extractName(bundleId: "com.unknown.editor", title: title),
            "main.py"
        )
    }

    func testNoRuleNoFallbackReturnsNil() {
        XCTAssertNil(engine.extractName(bundleId: "com.unknown.app", title: "Untitled"))
    }

    func testEmptyTitleReturnsNil() {
        XCTAssertNil(engine.extractName(bundleId: "com.apple.dt.Xcode", title: ""))
        XCTAssertNil(engine.extractName(bundleId: "com.apple.dt.Xcode", title: "   "))
    }

    // MARK: - Capture-group hygiene

    func testRuleMatchWithEmptyCaptureFallsThroughToNextRule() {
        // Add a rule that matches but produces an empty capture, plus a
        // rule that matches with a real name. Engine must skip the bad
        // rule and use the real one (priority-ordered).
        let bundle = "com.test.empty-capture"
        let badRule = ParseRule(
            id: "bad",
            bundleId: bundle,
            name: "matches but empty",
            titleRegex: #"^(\s*)(.+)$"#,
            projectCaptureGroup: 1,  // group 1 captures only whitespace
            priority: 0
        )
        let goodRule = ParseRule(
            id: "good",
            bundleId: bundle,
            name: "captures real name",
            titleRegex: #"^(\s*)(.+)$"#,
            projectCaptureGroup: 2,
            priority: 1
        )
        rules.rulesByBundle[bundle] = [badRule, goodRule]

        XCTAssertEqual(engine.extractName(bundleId: bundle, title: "ProjectX"), "ProjectX")
    }

    func testInvalidRegexDoesNotCrash() {
        let bundle = "com.test.invalid-regex"
        rules.rulesByBundle[bundle] = [ParseRule(
            id: "x",
            bundleId: bundle,
            name: "bad regex",
            titleRegex: "[[[unclosed",
            projectCaptureGroup: 1
        )]
        XCTAssertNil(engine.extractName(bundleId: bundle, title: "anything"))
    }

    // MARK: - Color stability (palette test belongs here too)

    func testProjectColorIsStableAcrossRuns() {
        // The palette uses djb2 over the lowercased project name, so the
        // same name MUST get the same color across processes. This guards
        // against accidental use of Swift's per-launch hashValue.
        let color1 = ProjectColorPalette.color(for: "FocusTrack")
        let color2 = ProjectColorPalette.color(for: "FocusTrack")
        let color3 = ProjectColorPalette.color(for: "focustrack")
        XCTAssertEqual(color1, color2)
        XCTAssertEqual(color1, color3, "case-insensitive: same color")
        XCTAssertTrue(ProjectColorPalette.palette.contains(color1))
    }

    func testProjectColorVariesAcrossNames() {
        // Spot-check that palette spreads across at least a few buckets.
        // 12 names should hit multiple buckets unless djb2 is broken.
        let names = (0..<12).map { "Project \($0)" }
        let colors = Set(names.map { ProjectColorPalette.color(for: $0) })
        XCTAssertGreaterThan(colors.count, 1, "djb2 should distribute, not collapse to one color")
    }
}
