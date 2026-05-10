import Foundation

enum DurationFormatter {
    /// Formats a duration as "Xh Ym" (or "Ym" if h == 0). With seconds
    /// included, appends "Zs". Negative inputs clamp to 0.
    static func format(_ seconds: TimeInterval, includeSeconds: Bool = false) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60

        if includeSeconds {
            if h > 0 {
                return "\(h)h \(String(format: "%02d", m))m \(String(format: "%02d", s))s"
            } else if m > 0 {
                return "\(m)m \(String(format: "%02d", s))s"
            } else {
                return "\(s)s"
            }
        }
        if h > 0 {
            return "\(h)h \(String(format: "%02d", m))m"
        }
        return "\(m)m"
    }
}
