import SwiftUI

struct SessionDetailSheet: View {

    enum Assignment: Equatable {
        case keep
        case unattribute
        case existing(String)  // project id
        case new(String)       // project name to create
    }

    struct SaveResult {
        let sessionId: String
        let assignment: Assignment
    }

    let session: Session
    let projects: [Project]
    let trackedApps: [String: TrackedApp]
    let onSave: (SaveResult) -> Void
    let onDelete: (String) -> Void
    let onCancel: () -> Void

    @State private var pickerSelection: PickerOption
    @State private var newProjectName: String = ""
    @State private var deleteConfirmVisible = false

    enum PickerOption: Hashable {
        case keep
        case unattribute
        case existing(String)
        case createNew
    }

    init(
        session: Session,
        projects: [Project],
        trackedApps: [String: TrackedApp],
        onSave: @escaping (SaveResult) -> Void,
        onDelete: @escaping (String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.session = session
        self.projects = projects
        self.trackedApps = trackedApps
        self.onSave = onSave
        self.onDelete = onDelete
        self.onCancel = onCancel
        _pickerSelection = State(initialValue: .keep)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Session detail")
                .font(.title3.weight(.semibold))

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                row("App", value: appName)
                row("Window title", value: session.windowTitle ?? "—")
                row("Started", value: format(session.startedAt))
                row("Ended", value: session.endedAt.map(format) ?? "(open)")
                row("Duration", value: durationLabel)
                row("Idle", value: "\(session.idleSeconds)s")
                row("Idle truncated", value: session.wasIdleTruncated ? "yes" : "no")
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Assign project").font(.callout.weight(.semibold))
                Picker("", selection: $pickerSelection) {
                    Text("Keep current").tag(PickerOption.keep)
                    Text("Unattribute").tag(PickerOption.unattribute)
                    Divider()
                    ForEach(activeProjects, id: \.id) { p in
                        Text(p.name).tag(PickerOption.existing(p.id))
                    }
                    Divider()
                    Text("+ New project…").tag(PickerOption.createNew)
                }
                .labelsHidden()
                if pickerSelection == .createNew {
                    TextField("Project name", text: $newProjectName)
                        .textFieldStyle(.roundedBorder)
                }
            }

            Spacer(minLength: 4)

            HStack {
                Button(role: .destructive) { deleteConfirmVisible = true } label: {
                    Text("Delete session")
                }
                .confirmationDialog(
                    "Delete this session?",
                    isPresented: $deleteConfirmVisible,
                    titleVisibility: .visible
                ) {
                    Button("Delete", role: .destructive) { onDelete(session.id) }
                    Button("Cancel", role: .cancel) {}
                }
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(saveDisabled)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private var appName: String {
        trackedApps[session.bundleId]?.displayName ?? session.bundleId
    }

    private var durationLabel: String {
        let start = Timestamp.parse(session.startedAt) ?? Date()
        let end = session.endedAt.flatMap(Timestamp.parse) ?? Date()
        return DurationFormatter.format(end.timeIntervalSince(start), includeSeconds: true)
    }

    private var activeProjects: [Project] {
        projects.filter { $0.deletedAt == nil && !$0.archived }
            .sorted { $0.name < $1.name }
    }

    private var saveDisabled: Bool {
        if case .createNew = pickerSelection {
            return newProjectName.trimmingCharacters(in: .whitespaces).isEmpty
        }
        return false
    }

    private func save() {
        let assignment: Assignment
        switch pickerSelection {
        case .keep: assignment = .keep
        case .unattribute: assignment = .unattribute
        case .existing(let id): assignment = .existing(id)
        case .createNew:
            let trimmed = newProjectName.trimmingCharacters(in: .whitespaces)
            assignment = .new(trimmed)
        }
        onSave(SaveResult(sessionId: session.id, assignment: assignment))
    }

    @ViewBuilder
    private func row(_ label: String, value: String) -> some View {
        GridRow {
            Text(label.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
            Text(value)
                .font(.callout)
        }
    }

    private func format(_ ts: String) -> String {
        guard let date = Timestamp.parse(ts) else { return ts }
        return SessionCSVExporter.localISOFormatter.string(from: date)
    }
}
