import SwiftUI

struct ParseRulesSettingsView: View {
    @ObservedObject var context: SettingsContext
    @State private var rules: [ParseRule] = []
    @State private var editing: ParseRuleDraft?
    @State private var deleteCandidate: ParseRule?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("\(rules.count) rule\(rules.count == 1 ? "" : "s")")
                    .foregroundStyle(.secondary)
                    .font(.callout)
                Spacer()
                Button(action: { editing = ParseRuleDraft.empty() }) {
                    Label("New Rule…", systemImage: "plus")
                }
                .controlSize(.regular)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.regularMaterial)

            Divider()

            List {
                ForEach(groupedRules.keys.sorted(), id: \.self) { bundleId in
                    Section {
                        ForEach(groupedRules[bundleId] ?? [], id: \.id) { rule in
                            row(for: rule)
                        }
                    } header: {
                        Text(bundleId)
                            .font(.callout.weight(.semibold))
                            .textCase(nil)
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
        .onAppear(perform: reload)
        .sheet(item: $editing) { draft in
            ParseRuleEditSheet(
                draft: draft,
                onSave: { save(draft: $0) },
                onCancel: { editing = nil }
            )
        }
        .confirmationDialog(
            deleteConfirmTitle,
            isPresented: deleteDialogVisible,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let r = deleteCandidate { delete(rule: r) }
                deleteCandidate = nil
            }
            Button("Cancel", role: .cancel) { deleteCandidate = nil }
        } message: {
            Text(deleteCandidate?.isBuiltin == true
                 ? "This is a built-in rule and won't auto-restore."
                 : "Sessions previously matched by this rule keep their existing project.")
        }
    }

    private var groupedRules: [String: [ParseRule]] {
        Dictionary(grouping: rules) { $0.bundleId }
            .mapValues { $0.sorted { $0.priority < $1.priority } }
    }

    private var deleteDialogVisible: Binding<Bool> {
        Binding(
            get: { deleteCandidate != nil },
            set: { if !$0 { deleteCandidate = nil } }
        )
    }

    private var deleteConfirmTitle: String {
        deleteCandidate?.isBuiltin == true ? "Delete built-in rule?" : "Delete rule?"
    }

    private func row(for rule: ParseRule) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(rule.name).font(.callout.weight(.medium))
                    if rule.isBuiltin {
                        Text("BUILT-IN")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.15)))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(rule.titleRegex)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text("Group \(rule.projectCaptureGroup) · priority \(rule.priority)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Button("Edit") { editing = ParseRuleDraft(from: rule) }
                .controlSize(.small)
            Button(role: .destructive) { deleteCandidate = rule } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Actions

    private func reload() {
        rules = (try? context.parseRuleRepo.fetchAll()) ?? []
    }

    private func delete(rule: ParseRule) {
        try? context.parseRuleRepo.softDelete(rule.id)
        reload()
    }

    private func save(draft: ParseRuleDraft) {
        editing = nil
        let new = ParseRule(
            id: draft.id ?? UUID().uuidString,
            bundleId: draft.bundleId,
            bundleIdPattern: draft.bundleIdPattern.isEmpty ? nil : draft.bundleIdPattern,
            name: draft.name,
            titleRegex: draft.titleRegex,
            projectCaptureGroup: draft.projectCaptureGroup,
            priority: draft.priority,
            isBuiltin: false  // user-edited rule is no longer "builtin"
        )
        if draft.id == nil {
            try? context.parseRuleRepo.insert(new)
        } else {
            try? context.parseRuleRepo.update(new)
        }
        reload()
    }
}

struct ParseRuleDraft: Identifiable {
    let id: String?  // nil → new
    var bundleId: String
    var bundleIdPattern: String
    var name: String
    var titleRegex: String
    var projectCaptureGroup: Int
    var priority: Int

    static func empty() -> ParseRuleDraft {
        ParseRuleDraft(
            id: nil,
            bundleId: "",
            bundleIdPattern: "",
            name: "",
            titleRegex: "",
            projectCaptureGroup: 1,
            priority: 0
        )
    }

    init(
        id: String?,
        bundleId: String,
        bundleIdPattern: String,
        name: String,
        titleRegex: String,
        projectCaptureGroup: Int,
        priority: Int
    ) {
        self.id = id
        self.bundleId = bundleId
        self.bundleIdPattern = bundleIdPattern
        self.name = name
        self.titleRegex = titleRegex
        self.projectCaptureGroup = projectCaptureGroup
        self.priority = priority
    }

    init(from rule: ParseRule) {
        self.init(
            id: rule.id,
            bundleId: rule.bundleId,
            bundleIdPattern: rule.bundleIdPattern ?? "",
            name: rule.name,
            titleRegex: rule.titleRegex,
            projectCaptureGroup: rule.projectCaptureGroup,
            priority: rule.priority
        )
    }
}
