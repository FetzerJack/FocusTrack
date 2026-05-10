import Foundation
@testable import FocusTrack

final class MockNameExtractor: ProjectNameExtractor {
    /// Map (bundleId, title) → resolved name. Returns nil for unmapped pairs.
    var responses: [String: String?] = [:]
    /// Convenience: applies to all titles for a given bundle id.
    var bundleResponses: [String: String?] = [:]

    func key(_ bundleId: String, _ title: String) -> String { "\(bundleId)|\(title)" }

    func mock(bundleId: String, title: String, name: String?) {
        responses[key(bundleId, title)] = name
    }

    func mock(anyTitleFor bundleId: String, name: String?) {
        bundleResponses[bundleId] = name
    }

    func extractName(bundleId: String, title: String) -> String? {
        if let exact = responses[key(bundleId, title)] { return exact }
        if let bundleHit = bundleResponses[bundleId] { return bundleHit }
        return nil
    }
}

/// Mock parse-rule lookup for RulesEngineTests.
final class MockParseRuleLookup: ParseRuleLookup {
    var rulesByBundle: [String: [ParseRule]] = [:]
    var error: Error?

    func findActiveForBundleId(_ bundleId: String) throws -> [ParseRule] {
        if let error = error { throw error }
        return rulesByBundle[bundleId] ?? []
    }
}
