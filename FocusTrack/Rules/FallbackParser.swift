import Foundation

/// Generic separator-based parser used when no per-app rule matches.
///
/// Strategy:
/// 1. Try common separators in order; the first one that splits the title
///    into 2+ segments wins.
/// 2. Among segments, prefer ones that look like filenames (known extension)
///    or paths (contain `/`).
/// 3. If nothing strong matches, return the longest reasonable segment —
///    but only if it doesn't look like a generic UI string ("Untitled",
///    "New Tab", etc.). It is better to be unattributed than to invent a
///    project name.
struct FallbackParser {

    static let separators: [String] = [" — ", " – ", " - ", " | ", " :: "]

    private static let fileExtensions: Set<String> = [
        "swift", "ts", "tsx", "js", "jsx", "py", "go", "rs", "rb",
        "java", "kt", "cpp", "c", "h", "m", "mm", "fig", "prproj",
        "aep", "psd", "ai", "sketch", "md", "json", "yaml", "yml", "toml",
    ]

    private static let genericTitles: Set<String> = [
        "untitled", "new tab", "window", "tab", "document",
        "new document", "no name", "new", "home", "start page",
    ]

    func parse(_ title: String) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let segments = split(trimmed)
        guard segments.count > 1 else { return nil }

        // 1. File-extension hit wins.
        if let fileSegment = segments.first(where: { hasKnownExtension($0) }) {
            return fileSegment
        }
        // 2. Path-like segment.
        if let pathSegment = segments.first(where: { $0.contains("/") }) {
            return pathSegment
        }
        // 3. Longest reasonable segment, gated by genericness check.
        let candidate = segments.max(by: { $0.count < $1.count })
        if let candidate = candidate, isReasonable(candidate) {
            return candidate
        }
        return nil
    }

    // MARK: -

    private func split(_ s: String) -> [String] {
        for sep in Self.separators {
            let parts = s.components(separatedBy: sep)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if parts.count > 1 { return parts }
        }
        return [s]
    }

    private func hasKnownExtension(_ segment: String) -> Bool {
        guard let dot = segment.lastIndex(of: ".") else { return false }
        let ext = segment[segment.index(after: dot)...].lowercased()
        return Self.fileExtensions.contains(String(ext))
    }

    private func isReasonable(_ segment: String) -> Bool {
        guard segment.count > 2 else { return false }
        guard segment.rangeOfCharacter(from: .alphanumerics) != nil else { return false }
        if Self.genericTitles.contains(segment.lowercased()) { return false }
        return true
    }
}
