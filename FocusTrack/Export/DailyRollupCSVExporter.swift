import Foundation
import GRDB

/// Daily rollup CSV export. Spec §8.2.
///
/// One row per (local-date, project) pair, with sessions pro-rated across
/// midnight crossings — a session 11:55pm Mon → 12:30am Tue contributes
/// 5min to Mon and 30min to Tue. Project NULL renders as `(Unattributed)`.
/// Idle seconds are subtracted pro-rata, matching popover semantics.
struct DailyRollupCSVExporter {

    let dbQueue: DatabaseQueue

    static let header: [String] = [
        "date", "project", "total_seconds", "session_count", "apps_used",
    ]

    static let unattributedLabel = "(Unattributed)"

    func render(range: DateRange) throws -> Data {
        let rows = try renderRows(range: range)
        var writer = CSVWriter()
        writer.appendRow(Self.header)
        for row in rows { writer.appendRow(row) }
        return writer.data()
    }

    func export(range: DateRange, to url: URL) throws {
        try render(range: range).write(to: url)
    }

    func renderRows(range: DateRange) throws -> [[String]] {
        let now = Date()
        let cal = Calendar.current
        let dayFmt = SessionCSVExporter.dayFormatter

        let sessions = try fetchSessions(in: range)
        let projects = try projectsById()
        let apps = try appsByBundleId()

        struct Key: Hashable {
            let date: String
            let project: String
        }
        struct Bucket {
            var seconds: TimeInterval = 0
            var sessionCount: Int = 0
            var appNames: Set<String> = []
        }
        var buckets: [Key: Bucket] = [:]

        for s in sessions {
            guard let rawStart = Timestamp.parse(s.startedAt) else { continue }
            let rawEnd = s.endedAt.flatMap(Timestamp.parse) ?? now

            // Clip the whole session to the requested range.
            let clippedStart = max(rawStart, range.start)
            let clippedEnd = min(rawEnd, range.end)
            guard clippedEnd > clippedStart else { continue }

            // Total *unclipped* duration for the idle pro-rata denominator.
            let totalDuration = max(0.001, rawEnd.timeIntervalSince(rawStart))

            let projectName = s.projectId.flatMap { projects[$0]?.name } ?? Self.unattributedLabel
            let appName = apps[s.bundleId]?.displayName ?? s.bundleId

            var cursor = cal.startOfDay(for: clippedStart)
            while cursor < clippedEnd {
                let nextDay = cal.date(byAdding: .day, value: 1, to: cursor) ?? clippedEnd
                let segStart = max(clippedStart, cursor)
                let segEnd = min(clippedEnd, nextDay)
                if segEnd > segStart {
                    let segDuration = segEnd.timeIntervalSince(segStart)
                    let idlePortion = TimeInterval(s.idleSeconds) * (segDuration / totalDuration)
                    let netSeconds = max(0, segDuration - idlePortion)

                    let key = Key(date: dayFmt.string(from: cursor), project: projectName)
                    var b = buckets[key, default: Bucket()]
                    b.seconds += netSeconds
                    b.sessionCount += 1
                    b.appNames.insert(appName)
                    buckets[key] = b
                }
                cursor = nextDay
            }
        }

        return buckets.keys
            .sorted { a, b in
                if a.date != b.date { return a.date < b.date }
                return a.project < b.project
            }
            .map { key -> [String] in
                let b = buckets[key]!
                let appsList = b.appNames.sorted().joined(separator: "|")
                return [
                    key.date,
                    key.project,
                    String(Int(b.seconds.rounded())),
                    String(b.sessionCount),
                    appsList,
                ]
            }
    }

    static func suggestedFilename(range: DateRange) -> String {
        let fmt = SessionCSVExporter.dayFormatter
        let s = fmt.string(from: range.start)
        let endIncluded = range.end.addingTimeInterval(-1)
        let e = fmt.string(from: endIncluded)
        return "focustrack_daily_\(s)_\(e).csv"
    }

    // MARK: -

    private func fetchSessions(in range: DateRange) throws -> [Session] {
        let startTs = Timestamp.format(range.start)
        let endTs = Timestamp.format(range.end)
        return try dbQueue.read { db in
            try Session.fetchAll(
                db,
                sql: """
                SELECT * FROM sessions
                WHERE deleted_at IS NULL
                  AND started_at < :endTs
                  AND (ended_at IS NULL OR ended_at >= :startTs)
                ORDER BY started_at ASC
                """,
                arguments: ["startTs": startTs, "endTs": endTs]
            )
        }
    }

    private func projectsById() throws -> [String: Project] {
        try dbQueue.read { db in
            let projects = try Project.fetchAll(db)
            return Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
        }
    }

    private func appsByBundleId() throws -> [String: TrackedApp] {
        try dbQueue.read { db in
            let apps = try TrackedApp.fetchAll(db)
            return Dictionary(uniqueKeysWithValues: apps.map { ($0.bundleId, $0) })
        }
    }
}
