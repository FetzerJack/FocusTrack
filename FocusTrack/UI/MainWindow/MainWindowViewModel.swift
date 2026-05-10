import Foundation
import Combine
import GRDB
import os

@MainActor
final class MainWindowViewModel: ObservableObject {

    // MARK: - User-facing state

    enum Tab: String, CaseIterable, Identifiable {
        case summary, timeline, unattributed
        var id: String { rawValue }
        var label: String {
            switch self {
            case .summary: return "Summary"
            case .timeline: return "Timeline"
            case .unattributed: return "Unattributed"
            }
        }
    }

    @Published var rangePreset: DateRangePreset = .today
    @Published var customStart: Date = Date()
    @Published var customEnd: Date = Date()
    @Published var tab: Tab = .summary
    @Published var selectedProjectId: String? = nil

    var resolvedRange: DateRange {
        DateRangeResolver.resolve(
            preset: rangePreset,
            customStart: customStart,
            customEnd: customEnd
        )
    }

    // MARK: - Aggregates (driven by ValueObservation + 1 Hz timer)

    struct ProjectRow: Identifiable, Equatable {
        var id: String { projectId ?? "unattributed" }
        let projectId: String?
        let name: String
        let colorHex: String?
        let seconds: TimeInterval
        let percentage: Double
    }

    struct AppRow: Identifiable, Equatable {
        var id: String { bundleId }
        let bundleId: String
        let displayName: String
        let iconData: Data?
        let seconds: TimeInterval
        let percentage: Double
    }

    @Published private(set) var totalSeconds: TimeInterval = 0
    @Published private(set) var sessionCount: Int = 0
    @Published private(set) var projectRows: [ProjectRow] = []
    @Published private(set) var appRows: [AppRow] = []
    @Published private(set) var sessionsForRange: [Session] = []
    @Published private(set) var unattributedSessions: [Session] = []
    @Published private(set) var projects: [Project] = []
    @Published private(set) var trackedApps: [String: TrackedApp] = [:]
    @Published private(set) var isAXTrusted: Bool

    // MARK: -

    let dbQueue: DatabaseQueue
    /// Convenience alias for write paths in detail sheets / settings.
    var dbQueueForWrites: DatabaseQueue { dbQueue }
    private let permissions: PermissionsManager
    private let logger = Logger(subsystem: "com.fetzerdigital.FocusTrack", category: "mainwindow")

    private var cancellable: DatabaseCancellable?
    private var liveTimer: Timer?
    private var trustObserver: NSObjectProtocol?
    private var rangeWatcher: AnyCancellable?
    private var filterWatcher: AnyCancellable?

    init(dbQueue: DatabaseQueue, permissions: PermissionsManager) {
        self.dbQueue = dbQueue
        self.permissions = permissions
        self.isAXTrusted = permissions.isTrusted

        trustObserver = NotificationCenter.default.addObserver(
            forName: PermissionsManager.trustStateChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.isAXTrusted = self.permissions.isTrusted
            }
        }

        // Refetch when the range or custom dates change.
        rangeWatcher = Publishers
            .CombineLatest3($rangePreset, $customStart, $customEnd)
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .sink { [weak self] _, _, _ in
                Task { @MainActor [weak self] in self?.restartObservation() }
            }
        // Re-derive (no DB round-trip) when the project filter changes so
        // the By-App breakdown narrows to the selected project.
        filterWatcher = $selectedProjectId
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshDerivedNow() }
            }
    }

    deinit {
        if let trustObserver { NotificationCenter.default.removeObserver(trustObserver) }
    }

    // MARK: - Lifecycle

    func startObserving() {
        restartObservation()
        startLiveTimer()
    }

    func stopObserving() {
        cancellable?.cancel()
        cancellable = nil
        liveTimer?.invalidate()
        liveTimer = nil
    }

    private func restartObservation() {
        cancellable?.cancel()
        let range = resolvedRange
        let observation = ValueObservation.tracking { [weak self] db -> Snapshot in
            guard let self = self else { return .empty }
            return try self.fetch(db: db, range: range, projectFilter: self.selectedProjectId)
        }
        cancellable = observation.start(in: dbQueue) { [weak self] error in
            self?.logger.error("main window observation failed: \(error.localizedDescription)")
        } onChange: { [weak self] snapshot in
            self?.apply(snapshot: snapshot)
        }
    }

    private func startLiveTimer() {
        liveTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshDerivedNow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        liveTimer = timer
    }

    private func refreshDerivedNow() {
        // Recompute aggregates from cached sessions so the open session's
        // duration grows live while the window is visible, and so a project-
        // filter change re-narrows the By-App breakdown without a DB round-
        // trip.
        let snapshot = derive(
            sessions: sessionsForRange,
            projects: projects,
            trackedApps: trackedApps,
            range: resolvedRange,
            projectFilter: selectedProjectId
        )
        apply(snapshot: snapshot)
    }

    // MARK: - Fetch + derive

    private struct Snapshot {
        var totalSeconds: TimeInterval
        var sessionCount: Int
        var projectRows: [ProjectRow]
        var appRows: [AppRow]
        var sessionsForRange: [Session]
        var unattributedSessions: [Session]
        var projects: [Project]
        var trackedApps: [String: TrackedApp]
        static let empty = Snapshot(
            totalSeconds: 0, sessionCount: 0,
            projectRows: [], appRows: [],
            sessionsForRange: [], unattributedSessions: [],
            projects: [], trackedApps: [:]
        )
    }

    private func fetch(db: Database, range: DateRange, projectFilter: String?) throws -> Snapshot {
        let startTs = Timestamp.format(range.start)
        let endTs = Timestamp.format(range.end)
        let sessions = try Session.fetchAll(
            db,
            sql: """
            SELECT * FROM sessions
            WHERE deleted_at IS NULL
              AND started_at < :endTs
              AND (ended_at IS NULL OR ended_at >= :startTs)
            ORDER BY started_at DESC
            """,
            arguments: ["startTs": startTs, "endTs": endTs]
        )
        let projects = try Project.fetchAll(db)
        let apps = try TrackedApp
            .filter(Column("deleted_at") == nil)
            .fetchAll(db)
        let appsDict = Dictionary(uniqueKeysWithValues: apps.map { ($0.bundleId, $0) })

        return derive(
            sessions: sessions,
            projects: projects,
            trackedApps: appsDict,
            range: range,
            projectFilter: projectFilter
        )
    }

    /// Aggregates sessions into per-project + per-app rollups.
    ///
    /// `projectFilter` only narrows the per-app side: the project list still
    /// shows everything, but when a project is selected the By-App breakdown
    /// re-aggregates over only that project's sessions and percentages
    /// re-base against that project's total.
    private func derive(
        sessions: [Session],
        projects: [Project],
        trackedApps: [String: TrackedApp],
        range: DateRange,
        projectFilter: String?
    ) -> Snapshot {
        let now = Date()
        let projectsById = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })

        var byProject: [String?: TimeInterval] = [:]
        var byApp: [String: TimeInterval] = [:]

        for s in sessions {
            guard let rawStart = Timestamp.parse(s.startedAt) else { continue }
            let rawEnd = s.endedAt.flatMap(Timestamp.parse) ?? now
            let clippedStart = max(rawStart, range.start)
            let clippedEnd = min(min(rawEnd, range.end), now)
            guard clippedEnd > clippedStart else { continue }

            let clippedDuration = clippedEnd.timeIntervalSince(clippedStart)
            let totalDuration = max(0.001, rawEnd.timeIntervalSince(rawStart))
            let idleProRated = TimeInterval(s.idleSeconds) * (clippedDuration / totalDuration)
            let net = max(0, clippedDuration - idleProRated)

            byProject[s.projectId, default: 0] += net
            if projectFilter == nil || s.projectId == projectFilter {
                byApp[s.bundleId, default: 0] += net
            }
        }

        let projectTotal = byProject.values.reduce(0, +)
        let appTotal = byApp.values.reduce(0, +)

        var projectRows: [ProjectRow] = []
        for (pidOpt, secs) in byProject {
            let pct = projectTotal > 0 ? secs / projectTotal : 0
            if let pid = pidOpt, let p = projectsById[pid] {
                projectRows.append(ProjectRow(
                    projectId: p.id, name: p.name, colorHex: p.colorHex,
                    seconds: secs, percentage: pct
                ))
            } else if pidOpt == nil {
                projectRows.append(ProjectRow(
                    projectId: nil, name: "Unattributed", colorHex: nil,
                    seconds: secs, percentage: pct
                ))
            }
        }
        projectRows.sort { $0.seconds > $1.seconds }

        var appRows: [AppRow] = []
        for (bid, secs) in byApp {
            let pct = appTotal > 0 ? secs / appTotal : 0
            let app = trackedApps[bid]
            appRows.append(AppRow(
                bundleId: bid,
                displayName: app?.displayName ?? bid,
                iconData: app?.iconData,
                seconds: secs,
                percentage: pct
            ))
        }
        appRows.sort { $0.seconds > $1.seconds }

        let unattributed = sessions.filter { $0.projectId == nil }

        return Snapshot(
            totalSeconds: projectTotal,
            sessionCount: sessions.count,
            projectRows: projectRows,
            appRows: appRows,
            sessionsForRange: sessions,
            unattributedSessions: unattributed,
            projects: projects,
            trackedApps: trackedApps
        )
    }

    private func apply(snapshot: Snapshot) {
        totalSeconds = snapshot.totalSeconds
        sessionCount = snapshot.sessionCount
        projectRows = snapshot.projectRows
        appRows = snapshot.appRows
        sessionsForRange = snapshot.sessionsForRange
        unattributedSessions = snapshot.unattributedSessions
        projects = snapshot.projects
        trackedApps = snapshot.trackedApps
    }
}
