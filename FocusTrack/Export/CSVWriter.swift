import Foundation

/// Builds RFC 4180 CSV output. Quotes any field containing comma,
/// newline, CR, or quote; escapes internal quotes by doubling.
struct CSVWriter {
    private let separator: String = ","
    private let lineTerminator: String = "\r\n"
    private var lines: [String] = []

    static let utf8BOM: Data = Data([0xEF, 0xBB, 0xBF])

    mutating func appendRow(_ fields: [String]) {
        lines.append(fields.map(Self.escape).joined(separator: separator))
    }

    func data() -> Data {
        let body = lines.joined(separator: lineTerminator) + lineTerminator
        var out = Self.utf8BOM
        out.append(body.data(using: .utf8) ?? Data())
        return out
    }

    func string() -> String { lines.joined(separator: lineTerminator) + lineTerminator }

    static func escape(_ field: String) -> String {
        let needsQuotes = field.contains(",")
            || field.contains("\"")
            || field.contains("\n")
            || field.contains("\r")
        guard needsQuotes else { return field }
        let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }
}
