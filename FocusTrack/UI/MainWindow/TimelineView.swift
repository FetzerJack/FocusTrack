import SwiftUI
import Charts
import GRDB

struct TimelineView: View {
    @ObservedObject var viewModel: MainWindowViewModel
    @State private var detailSession: Session?

    private struct Bar: Identifiable {
        let id: String
        let day: String
        let start: Date
        let end: Date
        let projectColor: Color
        let isUnattributed: Bool
        let session: Session
    }

    var body: some View {
        Group {
            if filteredSessions.isEmpty {
                empty
            } else {
                chart
            }
        }
        .padding(20)
        .sheet(item: $detailSession) { session in
            SessionDetailSheet(
                session: session,
                projects: viewModel.projects,
                trackedApps: viewModel.trackedApps,
                onSave: { applyDetail($0) },
                onDelete: { deleteSession(id: $0) },
                onCancel: { detailSession = nil }
            )
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.bar.xaxis")
                .font(.largeTitle)
                .foregroundColor(.secondary)
            Text("No sessions in this range")
                .font(.callout)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var filteredSessions: [Session] {
        guard let pid = viewModel.selectedProjectId else { return viewModel.sessionsForRange }
        return viewModel.sessionsForRange.filter { $0.projectId == pid }
    }

    private var bars: [Bar] {
        let range = viewModel.resolvedRange
        let projectsById = Dictionary(uniqueKeysWithValues: viewModel.projects.map { ($0.id, $0) })
        let cal = Calendar.current
        let dayFmt = SessionCSVExporter.dayFormatter
        let now = Date()

        return filteredSessions.compactMap { s -> Bar? in
            guard let rawStart = Timestamp.parse(s.startedAt) else { return nil }
            let rawEnd = s.endedAt.flatMap(Timestamp.parse) ?? now
            let start = max(rawStart, range.start)
            let end = min(min(rawEnd, range.end), now)
            guard end > start else { return nil }
            let dayStart = cal.startOfDay(for: start)
            let day = dayFmt.string(from: dayStart)
            let project = s.projectId.flatMap { projectsById[$0] }
            let color: Color = project.flatMap { Color(hex: $0.colorHex) }
                ?? Color.secondary.opacity(0.5)
            return Bar(
                id: s.id,
                day: day,
                start: start,
                end: end,
                projectColor: color,
                isUnattributed: project == nil,
                session: s
            )
        }
    }

    private var chart: some View {
        Chart(bars) { bar in
            BarMark(
                xStart: .value("Start", bar.start),
                xEnd: .value("End", bar.end),
                y: .value("Day", bar.day)
            )
            .foregroundStyle(bar.projectColor)
            .opacity(bar.isUnattributed ? 0.45 : 1)
            .cornerRadius(2)
        }
        .chartXScale(domain: viewModel.resolvedRange.start...viewModel.resolvedRange.end)
        .chartXAxis {
            AxisMarks(position: .bottom)
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        if let bar = barAt(location: location, proxy: proxy, geometry: geo) {
                            detailSession = bar.session
                        }
                    }
            }
        }
        .frame(minHeight: 320)
    }

    private func barAt(location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> Bar? {
        let plotFrame = proxy.plotAreaFrame
        guard let frame = geometry[plotFrame] as CGRect? else { return nil }
        let local = CGPoint(x: location.x - frame.origin.x, y: location.y - frame.origin.y)
        guard frame.contains(location),
              let date: Date = proxy.value(atX: local.x),
              let day: String = proxy.value(atY: local.y) else { return nil }
        return bars.first { bar in
            bar.day == day && date >= bar.start && date <= bar.end
        }
    }

    // MARK: - Detail actions

    private func applyDetail(_ result: SessionDetailSheet.SaveResult) {
        detailSession = nil
        do {
            switch result.assignment {
            case .keep:
                break
            case .unattribute:
                try updateProject(sessionId: result.sessionId, to: nil)
            case .existing(let id):
                try updateProject(sessionId: result.sessionId, to: id)
            case .new(let name):
                let projectId = try createProjectIfNeeded(name: name)
                try updateProject(sessionId: result.sessionId, to: projectId)
            }
        } catch {
            // Surface to console for now; Pass 5 doesn't add an alert seam.
            print("session detail save failed: \(error)")
        }
    }

    private func updateProject(sessionId: String, to projectId: String?) throws {
        let now = Timestamp.now()
        try viewModel.dbQueueForWrites.write { db in
            try db.execute(
                sql: "UPDATE sessions SET project_id = ?, updated_at = ? WHERE id = ?",
                arguments: [projectId, now, sessionId]
            )
        }
    }

    private func createProjectIfNeeded(name: String) throws -> String {
        try viewModel.dbQueueForWrites.write { db in
            if let existing = try Project.fetchOne(
                db,
                sql: """
                SELECT * FROM projects WHERE deleted_at IS NULL AND archived = 0
                  AND LOWER(name) = LOWER(?) LIMIT 1
                """,
                arguments: [name]
            ) { return existing.id }
            var p = Project(name: name, colorHex: ProjectColorPalette.color(for: name))
            try p.insert(db)
            return p.id
        }
    }

    private func deleteSession(id: String) {
        do {
            let now = Timestamp.now()
            try viewModel.dbQueueForWrites.write { db in
                try db.execute(
                    sql: "UPDATE sessions SET deleted_at = ?, updated_at = ? WHERE id = ?",
                    arguments: [now, now, id]
                )
            }
        } catch {
            print("session delete failed: \(error)")
        }
        detailSession = nil
    }
}
