import Foundation

/// ISO8601 UTC strings with microsecond precision (6 fractional digits).
/// `DateFormatter` does not synthesize true microsecond accuracy from `Date`'s sub-millisecond
/// precision, but the `.SSSSSS` slot is reserved so the column type is consistent and parseable.
enum Timestamp {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSS'Z'"
        f.calendar = Calendar(identifier: .iso8601)
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    static func now() -> String { formatter.string(from: Date()) }
    static func format(_ date: Date) -> String { formatter.string(from: date) }
    static func parse(_ s: String) -> Date? { formatter.date(from: s) }
}
