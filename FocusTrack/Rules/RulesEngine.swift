import Foundation
import os

/// Pure project-name extractor. No DB writes — `SessionManager` performs
/// the project upsert inside its own write transaction so name resolution
/// and the session insert stay atomic.
///
/// Algorithm (spec §5.4):
/// 1. Active rules for the bundle id, ordered by priority asc.
/// 2. First rule whose regex matches and whose chosen capture group is
///    non-empty wins.
/// 3. Fall back to `FallbackParser` if no rule matched.
/// 4. Return nil → session is unattributed.
protocol ProjectNameExtractor {
    func extractName(bundleId: String, title: String) -> String?
}

protocol ParseRuleLookup {
    func findActiveForBundleId(_ bundleId: String) throws -> [ParseRule]
}

extension ParseRuleRepository: ParseRuleLookup {}

final class RulesEngine: ProjectNameExtractor {

    /// Captured names that match any of these (case-insensitive) are
    /// rejected. They're chrome / placeholder titles that editors display
    /// when no project is open; auto-creating a project for them is just
    /// noise. Users can still create matching projects manually.
    static let ignoredProjectNames: Set<String> = [
        "visual studio code",
        "code",
        "welcome",
        "extension",
        "extensions",
        "settings",
        "preferences",
        "release notes",
        "marketplace",
        "open folder",
        "no folder opened",
        "untitled",
        "new tab",
        "new window",
    ]

    private let parseRules: ParseRuleLookup
    private let fallback: FallbackParser
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "rules")

    init(parseRules: ParseRuleLookup, fallback: FallbackParser = FallbackParser()) {
        self.parseRules = parseRules
        self.fallback = fallback
    }

    func extractName(bundleId: String, title: String) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let rules: [ParseRule]
        do {
            rules = try parseRules.findActiveForBundleId(bundleId)
        } catch {
            logger.error("rule lookup failed: \(error.localizedDescription)")
            return nil
        }

        for rule in rules {
            if let name = applyRule(rule, to: trimmed), !isIgnored(name) {
                return name
            }
        }
        if let fallback = fallback.parse(trimmed), !isIgnored(fallback) {
            return fallback
        }
        return nil
    }

    private func isIgnored(_ name: String) -> Bool {
        Self.ignoredProjectNames.contains(name.lowercased())
    }

    // MARK: -

    private func applyRule(_ rule: ParseRule, to title: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: rule.titleRegex) else {
            logger.warning("invalid regex on rule \(rule.id, privacy: .public)")
            return nil
        }
        let nsTitle = title as NSString
        let range = NSRange(location: 0, length: nsTitle.length)
        guard let match = regex.firstMatch(in: title, options: [], range: range) else {
            return nil
        }
        let groupIndex = rule.projectCaptureGroup
        guard groupIndex >= 0, groupIndex < match.numberOfRanges else { return nil }
        let captureRange = match.range(at: groupIndex)
        guard captureRange.location != NSNotFound else { return nil }
        let captured = nsTitle
            .substring(with: captureRange)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return captured.isEmpty ? nil : captured
    }
}
