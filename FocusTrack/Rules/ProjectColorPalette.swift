import Foundation

/// 12-color palette for auto-assigning project colors. Selection is keyed by
/// a deterministic hash of the lowercased project name, so the same project
/// gets the same color across launches and even across reinstalls — using
/// `Hasher`/`hashValue` would NOT give that, since Swift randomizes hash
/// seeds per process.
enum ProjectColorPalette {
    static let palette: [String] = [
        "#3B82F6", "#10B981", "#F59E0B", "#EF4444",
        "#8B5CF6", "#EC4899", "#14B8A6", "#F97316",
        "#06B6D4", "#84CC16", "#A855F7", "#6366F1",
    ]

    static func color(for projectName: String) -> String {
        let normalized = projectName.lowercased()
        let hash = djb2(normalized)
        let index = Int(hash % UInt64(palette.count))
        return palette[index]
    }

    /// djb2 over UTF-8 bytes. Stable across processes and macOS versions.
    private static func djb2(_ s: String) -> UInt64 {
        var hash: UInt64 = 5381
        for byte in s.utf8 {
            hash = ((hash &<< 5) &+ hash) &+ UInt64(byte)
        }
        return hash
    }
}
