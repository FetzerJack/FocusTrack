import Foundation

/// Window-title normalization for dedup comparison.
///
/// Strip leading "●", "•", "◉" (and any whitespace that follows each), then
/// trim trailing whitespace. Editors that mark unsaved state with a leading
/// bullet (VS Code, Sublime, etc.) emit spurious `kAXTitleChangedNotification`
/// fires every time the modified flag toggles — normalizing them to the same
/// string suppresses that noise without dropping real title changes.
enum TitleNormalizer {
    private static let leadingMarkers: Set<Character> = ["●", "•", "◉"]

    static func normalize(_ title: String) -> String {
        var s = title.trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = s.first, leadingMarkers.contains(first) {
            s.removeFirst()
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }
}
