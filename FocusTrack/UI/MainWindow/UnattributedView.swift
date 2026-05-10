import SwiftUI
import GRDB

struct UnattributedView: View {
    @ObservedObject var viewModel: MainWindowViewModel
    @State private var selection = Set<String>()
    @State private var bulkAssignmentSheet = false
    @State private var bulkProjectName: String = ""
    @State private var bulkPickerSelection: SessionDetailSheet.PickerOption = .keep

    var body: some View {
        VStack(spacing: 0) {
            if !selection.isEmpty {
                bulkActionBar
            }
            Table(viewModel.unattributedSessions, selection: $selection) {
                TableColumn("Date / Time") { s in
                    Text(formatDateTime(s.startedAt))
                        .font(.callout.monospacedDigit())
                }
                TableColumn("Duration") { s in
                    Text(durationLabel(for: s))
                        .font(.callout.monospacedDigit())
                }
                TableColumn("App") { s in
                    HStack(spacing: 6) {
                        AppIconView(data: viewModel.trackedApps[s.bundleId]?.iconData)
                            .frame(width: 16, height: 16)
                        Text(viewModel.trackedApps[s.bundleId]?.displayName ?? s.bundleId)
                            .font(.callout)
                    }
                }
                TableColumn("Window title") { s in
                    Text(s.windowTitle ?? "—")
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                TableColumn("Project") { s in
                    AssignProjectMenu(
                        session: s,
                        projects: viewModel.projects,
                        onAssign: { result in apply(result) }
                    )
                }
            }
        }
        .padding(20)
        .sheet(isPresented: $bulkAssignmentSheet) { bulkSheet }
    }

    private var bulkActionBar: some View {
        HStack(spacing: 12) {
            Text("\(selection.count) selected")
                .font(.callout.weight(.semibold))
            Spacer()
            Button("Assign Project…") {
                bulkPickerSelection = .keep
                bulkProjectName = ""
                bulkAssignmentSheet = true
            }
            Button("Unassign", action: bulkUnassign)
            Button(role: .destructive, action: bulkDelete) {
                Text("Delete")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.10))
    }

    private var bulkSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Assign \(selection.count) sessions").font(.title3.weight(.semibold))
            Picker("Project", selection: $bulkPickerSelection) {
                Text("Pick existing…").tag(SessionDetailSheet.PickerOption.keep)
                ForEach(activeProjects, id: \.id) { p in
                    Text(p.name).tag(SessionDetailSheet.PickerOption.existing(p.id))
                }
                Divider()
                Text("+ New project…").tag(SessionDetailSheet.PickerOption.createNew)
            }
            if bulkPickerSelection == .createNew {
                TextField("Project name", text: $bulkProjectName)
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer()
                Button("Cancel") { bulkAssignmentSheet = false }
                Button("Apply") { bulkApply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(applyDisabled)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private var activeProjects: [Project] {
        viewModel.projects.filter { $0.deletedAt == nil && !$0.archived }
            .sorted { $0.name < $1.name }
    }

    private var applyDisabled: Bool {
        switch bulkPickerSelection {
        case .keep: return true
        case .createNew:
            return bulkProjectName.trimmingCharacters(in: .whitespaces).isEmpty
        default: return false
        }
    }

    // MARK: - Actions

    private func apply(_ result: SessionDetailSheet.SaveResult) {
        do {
            switch result.assignment {
            case .keep: break
            case .unattribute:
                try writeProject([result.sessionId], to: nil)
            case .existing(let id):
                try writeProject([result.sessionId], to: id)
            case .new(let name):
                let pid = try createProjectIfNeeded(name: name)
                try writeProject([result.sessionId], to: pid)
            }
        } catch {
            print("apply unattributed assignment failed: \(error)")
        }
    }

    private func bulkApply() {
        let ids = Array(selection)
        do {
            switch bulkPickerSelection {
            case .keep: break
            case .createNew:
                let pid = try createProjectIfNeeded(name: bulkProjectName.trimmingCharacters(in: .whitespaces))
                try writeProject(ids, to: pid)
            case .existing(let pid):
                try writeProject(ids, to: pid)
            case .unattribute:
                try writeProject(ids, to: nil)
            }
        } catch {
            print("bulk assign failed: \(error)")
        }
        bulkAssignmentSheet = false
        selection.removeAll()
    }

    private func bulkUnassign() {
        do { try writeProject(Array(selection), to: nil) }
        catch { print("bulk unassign failed: \(error)") }
        selection.removeAll()
    }

    private func bulkDelete() {
        let now = Timestamp.now()
        let ids = Array(selection)
        do {
            try viewModel.dbQueueForWrites.write { db in
                for id in ids {
                    try db.execute(
                        sql: "UPDATE sessions SET deleted_at = ?, updated_at = ? WHERE id = ?",
                        arguments: [now, now, id]
                    )
                }
            }
        } catch {
            print("bulk delete failed: \(error)")
        }
        selection.removeAll()
    }

    private func writeProject(_ sessionIds: [String], to projectId: String?) throws {
        let now = Timestamp.now()
        try viewModel.dbQueueForWrites.write { db in
            for id in sessionIds {
                try db.execute(
                    sql: "UPDATE sessions SET project_id = ?, updated_at = ? WHERE id = ?",
                    arguments: [projectId, now, id]
                )
            }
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

    // MARK: - Formatting

    private func formatDateTime(_ ts: String) -> String {
        guard let date = Timestamp.parse(ts) else { return ts }
        return SessionCSVExporter.localISOFormatter.string(from: date)
    }

    private func durationLabel(for s: Session) -> String {
        let start = Timestamp.parse(s.startedAt) ?? Date()
        let end = s.endedAt.flatMap(Timestamp.parse) ?? Date()
        return DurationFormatter.format(end.timeIntervalSince(start))
    }
}

private struct AssignProjectMenu: View {
    let session: Session
    let projects: [Project]
    let onAssign: (SessionDetailSheet.SaveResult) -> Void
    @State private var newProjectName: String = ""
    @State private var newProjectVisible = false

    var body: some View {
        Menu("Assign…") {
            Button("Unattributed (no change)") {}
                .disabled(true)
            Divider()
            ForEach(activeProjects, id: \.id) { p in
                Button(p.name) {
                    onAssign(SessionDetailSheet.SaveResult(
                        sessionId: session.id,
                        assignment: .existing(p.id)
                    ))
                }
            }
            Divider()
            Button("+ New project…") { newProjectVisible = true }
        }
        .menuStyle(.borderlessButton)
        .sheet(isPresented: $newProjectVisible) {
            VStack(alignment: .leading, spacing: 12) {
                Text("New project").font(.title3.weight(.semibold))
                TextField("Project name", text: $newProjectName)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { newProjectVisible = false }
                    Button("Create") {
                        let trimmed = newProjectName.trimmingCharacters(in: .whitespaces)
                        if !trimmed.isEmpty {
                            onAssign(SessionDetailSheet.SaveResult(
                                sessionId: session.id,
                                assignment: .new(trimmed)
                            ))
                        }
                        newProjectVisible = false
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(newProjectName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 360)
        }
    }

    private var activeProjects: [Project] {
        projects.filter { $0.deletedAt == nil && !$0.archived }
            .sorted { $0.name < $1.name }
    }
}
