import Foundation
import Combine
import GRDB
import os

@MainActor
final class PopoverViewModel: ObservableObject {

    enum StatusPill: Equatable {
        case active
        case idle
        case permissionRequired
    }

    struct Row: Identifiable, Equatable {
        /// Composite key — sessions are grouped by (project, app) so a
        /// project worked on in two editors shows two distinct rows.
        let id: String
        let projectName: String
        let appName: String?
        let colorHex: String?  // nil → unattributed
        let seconds: TimeInterval
        let percentage: Double
    }

    @Published private(set) var totalSeconds: TimeInterval = 0
    @Published private(set) var rows: [Row] = []
    @Published private(set) var statusPill: StatusPill = .idle

    private let dbQueue: DatabaseQueue
    private let permissions: PermissionsManager
    private let focusMonitor: FocusMonitor
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "statusitem")

    private var cancellable: DatabaseCancellable?
    private var refreshTimer: Timer?
    private var trustObserver: NSObjectProtocol?
    private var sessionObserver: NSObjectProtocol?

    init(
        dbQueue: DatabaseQueue,
        permissions: PermissionsManager,
        focusMonitor: FocusMonitor
    ) {
        self.dbQueue = dbQueue
        self.permissions = permissions
        self.focusMonitor = focusMonitor
        self.statusPill = Self.pill(
            trusted: permissions.isTrusted,
            hasOpen: focusMonitor.hasOpenSession
        )

        trustObserver = NotificationCenter.default.addObserver(
            forName: PermissionsManager.trustStateChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshPill() }
        }
        sessionObserver = NotificationCenter.default.addObserver(
            forName: FocusMonitor.openSessionStateChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshPill() }
        }
    }

    deinit {
        if let t = trustObserver { NotificationCenter.default.removeObserver(t) }
        if let s = sessionObserver { NotificationCenter.default.removeObserver(s) }
    }

    /// Begin observing session changes. Call from `popoverWillShow`.
    /// Combines two refresh sources:
    ///   - GRDB `ValueObservation` for DB-write events (session insert / close)
    ///   - 1 Hz timer so the OPEN session's growing duration stays visible
    ///     even when nothing else is changing.
    func startObserving() {
        guard cancellable == nil else { return }
        let observation = ValueObservation.tracking { [weak self] db -> AggregationResult in
            guard let self = self else { return AggregationResult(total: 0, rows: []) }
            return try self.aggregateToday(db: db)
        }
        cancellable = observation.start(in: dbQueue) { [weak self] error in
            self?.logger.error("popover observation failed: \(error.localizedDescription)")
        } onChange: { [weak self] result in
            guard let self = self else { return }
            self.totalSeconds = result.total
            self.rows = result.rows
        }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshNow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    /// Stop observing session changes. Call from `popoverDidClose`.
    func stopObserving() {
        cancellable?.cancel()
        cancellable = nil
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    private func refreshNow() {
        do {
            let result = try dbQueue.read { db in try aggregateToday(db: db) }
            totalSeconds = result.total
            rows = result.rows
        } catch {
            logger.error("popover live refresh failed: \(error.localizedDescription)")
        }
    }

    // MARK: -

    private func refreshPill() {
        statusPill = Self.pill(
            trusted: permissions.isTrusted,
            hasOpen: focusMonitor.hasOpenSession
        )
    }

    private static func pill(trusted: Bool, hasOpen: Bool) -> StatusPill {
        if !trusted { return .permissionRequired }
        return hasOpen ? .active : .idle
    }

    // MARK: - Aggregation

    private struct AggregationResult {
        let total: TimeInterval
        let rows: [Row]
    }

    private struct GroupKey: Hashable {
        let projectKey: String   // project id or "unattributed"
        let bundleId: String
    }

    private func aggregateToday(db: Database) throws -> AggregationResult {
        let now = Date()
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: now)
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
        let todayStartTs = Timestamp.format(todayStart)
        let tomorrowStartTs = Timestamp.format(tomorrowStart)

        // Fetch sessions whose [started_at, ended_at] interval overlaps
        // today's local window. Critical for sessions that opened before
        // local midnight and are still running — without this they'd vanish
        // from "Today" the moment the date rolled over, even though they
        // are actively accruing time.
        let sessions = try Session.fetchAll(
            db,
            sql: """
            SELECT * FROM sessions
            WHERE deleted_at IS NULL
              AND started_at < :tomorrowStart
              AND (ended_at IS NULL OR ended_at >= :todayStart)
            """,
            arguments: ["tomorrowStart": tomorrowStartTs, "todayStart": todayStartTs]
        )

        var byKey: [GroupKey: TimeInterval] = [:]
        for s in sessions {
            let rawStart = Timestamp.parse(s.startedAt) ?? now
            let rawEnd = s.endedAt.flatMap(Timestamp.parse) ?? now

            // Clip to [todayStart, tomorrowStart, now].
            let clippedStart = max(rawStart, todayStart)
            let clippedEnd = min(min(rawEnd, tomorrowStart), now)
            guard clippedEnd > clippedStart else { continue }

            let clippedDuration = clippedEnd.timeIntervalSince(clippedStart)
            let totalDuration = max(0.001, rawEnd.timeIntervalSince(rawStart))
            // Pro-rate idle seconds by what fraction of the session falls
            // inside today — keeps the math correct for sessions that span
            // midnight with idle accumulated overall.
            let idleProRated = TimeInterval(s.idleSeconds) * (clippedDuration / totalDuration)
            var seconds = clippedDuration - idleProRated
            if seconds < 0 { seconds = 0 }

            let key = GroupKey(
                projectKey: s.projectId ?? "unattributed",
                bundleId: s.bundleId
            )
            byKey[key, default: 0] += seconds
        }

        let total = byKey.values.reduce(0, +)

        // Pull project + tracked-app metadata in two scoped queries.
        let projectIds = Set(byKey.keys.compactMap { $0.projectKey == "unattributed" ? nil : $0.projectKey })
        var projectsById: [String: Project] = [:]
        if !projectIds.isEmpty {
            let ids = Array(projectIds)
            let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
            let projects = try Project.fetchAll(
                db,
                sql: """
                SELECT * FROM projects
                WHERE id IN (\(placeholders))
                  AND deleted_at IS NULL
                """,
                arguments: StatementArguments(ids)
            )
            projectsById = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
        }

        let bundleIds = Set(byKey.keys.map(\.bundleId))
        var appsByBundleId: [String: TrackedApp] = [:]
        if !bundleIds.isEmpty {
            let ids = Array(bundleIds)
            let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
            let apps = try TrackedApp.fetchAll(
                db,
                sql: """
                SELECT * FROM tracked_apps
                WHERE bundle_id IN (\(placeholders))
                  AND deleted_at IS NULL
                """,
                arguments: StatementArguments(ids)
            )
            appsByBundleId = Dictionary(uniqueKeysWithValues: apps.map { ($0.bundleId, $0) })
        }

        var rows: [Row] = []
        for (key, seconds) in byKey {
            let pct = total > 0 ? seconds / total : 0
            let appName = appsByBundleId[key.bundleId]?.displayName

            if key.projectKey == "unattributed" {
                rows.append(Row(
                    id: "unattributed:\(key.bundleId)",
                    projectName: "Unattributed",
                    appName: appName,
                    colorHex: nil,
                    seconds: seconds,
                    percentage: pct
                ))
            } else if let p = projectsById[key.projectKey] {
                rows.append(Row(
                    id: "\(p.id):\(key.bundleId)",
                    projectName: p.name,
                    appName: appName,
                    colorHex: p.colorHex,
                    seconds: seconds,
                    percentage: pct
                ))
            }
        }
        rows.sort { $0.seconds > $1.seconds }
        return AggregationResult(total: total, rows: rows)
    }
}
