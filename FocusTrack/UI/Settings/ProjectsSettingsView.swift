import SwiftUI

struct ProjectsSettingsView: View {
    @ObservedObject var context: SettingsContext
    @State private var projects: [Project] = []
    @State private var renameTarget: Project?
    @State private var renameDraft: String = ""
    @State private var mergeSource: Project?
    @State private var mergeTargetId: String?
    @State private var recolorTarget: Project?
    @State private var recolorChoice: String = ProjectColorPalette.palette[0]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("\(projects.count) project\(projects.count == 1 ? "" : "s")")
                    .foregroundStyle(.secondary)
                    .font(.callout)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.regularMaterial)

            Divider()

            Table(projects) {
                TableColumn("Color") { p in
                    Circle()
                        .fill(Color(hex: p.colorHex) ?? .gray)
                        .frame(width: 14, height: 14)
                }
                .width(40)
                TableColumn("Name") { p in
                    HStack {
                        Text(p.name)
                        if p.archived {
                            Text("ARCHIVED")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 4)
                                .background(Capsule().stroke(Color.secondary, lineWidth: 0.5))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                TableColumn("Actions") { p in
                    HStack(spacing: 6) {
                        Button("Rename") {
                            renameDraft = p.name
                            renameTarget = p
                        }
                        Button("Recolor") {
                            recolorChoice = p.colorHex
                            recolorTarget = p
                        }
                        Button(p.archived ? "Unarchive" : "Archive") { toggleArchive(p) }
                        Button("Merge…") {
                            mergeTargetId = nil
                            mergeSource = p
                        }
                    }
                    .controlSize(.small)
                }
            }
            .frame(minHeight: 320)
        }
        .onAppear(perform: reload)
        .sheet(item: $renameTarget) { project in
            renameSheet(for: project)
        }
        .sheet(item: $recolorTarget) { project in
            recolorSheet(for: project)
        }
        .sheet(item: $mergeSource) { source in
            mergeSheet(source: source)
        }
    }

    private var activeProjects: [Project] {
        projects.filter { !$0.archived && $0.deletedAt == nil }
    }

    // MARK: - Sheets

    private func renameSheet(for project: Project) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename project").font(.title3.weight(.semibold))
            TextField("Name", text: $renameDraft)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { renameTarget = nil }
                Button("Save") {
                    var updated = project
                    updated.name = renameDraft.trimmingCharacters(in: .whitespaces)
                    if !updated.name.isEmpty {
                        try? context.projectRepo.update(updated)
                    }
                    renameTarget = nil
                    reload()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(renameDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func recolorSheet(for project: Project) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recolor project").font(.title3.weight(.semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(ProjectColorPalette.palette, id: \.self) { hex in
                    Button {
                        recolorChoice = hex
                    } label: {
                        ZStack {
                            Circle().fill(Color(hex: hex) ?? .gray)
                                .frame(width: 28, height: 28)
                            if hex == recolorChoice {
                                Circle().stroke(Color.primary, lineWidth: 2)
                                    .frame(width: 32, height: 32)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { recolorTarget = nil }
                Button("Save") {
                    var updated = project
                    updated.colorHex = recolorChoice
                    try? context.projectRepo.update(updated)
                    recolorTarget = nil
                    reload()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func mergeSheet(source: Project) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Merge \(source.name) into…").font(.title3.weight(.semibold))
            Picker("Target", selection: $mergeTargetId) {
                Text("Pick a project…").tag(String?.none)
                ForEach(activeProjects.filter { $0.id != source.id }, id: \.id) { p in
                    Text(p.name).tag(String?.some(p.id))
                }
            }
            .pickerStyle(.menu)
            Text("All sessions assigned to '\(source.name)' will be re-pointed to the chosen project, and '\(source.name)' will be archived.")
                .font(.caption).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { mergeSource = nil }
                Button("Merge") {
                    if let target = mergeTargetId {
                        try? context.projectRepo.merge(sourceId: source.id, into: target)
                    }
                    mergeSource = nil
                    reload()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(mergeTargetId == nil)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    // MARK: - Actions

    private func reload() {
        projects = ((try? context.projectRepo.fetchAll()) ?? [])
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    private func toggleArchive(_ project: Project) {
        var updated = project
        updated.archived.toggle()
        try? context.projectRepo.update(updated)
        reload()
    }
}
