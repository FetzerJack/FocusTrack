import SwiftUI

struct ParseRuleEditSheet: View {
    @State var draft: ParseRuleDraft
    let onSave: (ParseRuleDraft) -> Void
    let onCancel: () -> Void

    @State private var sampleTitles: String = ""
    @State private var regexCompileError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(draft.id == nil ? "New parse rule" : "Edit parse rule")
                .font(.title3.weight(.semibold))

            Form {
                TextField("Bundle ID", text: $draft.bundleId)
                TextField("Bundle ID pattern (optional, glob)", text: $draft.bundleIdPattern)
                TextField("Name", text: $draft.name)
                TextField("Title regex", text: $draft.titleRegex)
                    .font(.system(.body, design: .monospaced))
                Stepper(value: $draft.projectCaptureGroup, in: 0...10) {
                    Text("Capture group: \(draft.projectCaptureGroup)")
                }
                Stepper(value: $draft.priority, in: 0...100) {
                    Text("Priority: \(draft.priority)")
                }
            }
            .formStyle(.grouped)

            VStack(alignment: .leading, spacing: 6) {
                Text("Test against sample titles").font(.callout.weight(.semibold))
                Text("One title per line. Captured project name shows on the right.")
                    .font(.caption).foregroundColor(.secondary)
                TextEditor(text: $sampleTitles)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 80)
                    .border(Color.secondary.opacity(0.3))
                if let err = regexCompileError {
                    Text(err).font(.caption).foregroundColor(.red)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(testResults, id: \.input) { row in
                            HStack {
                                Text(row.input)
                                    .font(.system(.caption, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer()
                                Text(row.output)
                                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                                    .foregroundColor(row.matched ? .accentColor : .secondary)
                            }
                        }
                    }
                }
                .frame(minHeight: 60, maxHeight: 120)
            }

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Save") { onSave(draft) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(saveDisabled)
            }
        }
        .padding(20)
        .frame(width: 560, height: 540)
    }

    private var saveDisabled: Bool {
        draft.bundleId.trimmingCharacters(in: .whitespaces).isEmpty
            || draft.name.trimmingCharacters(in: .whitespaces).isEmpty
            || draft.titleRegex.trimmingCharacters(in: .whitespaces).isEmpty
            || regexCompileError != nil
    }

    private var testResults: [(input: String, output: String, matched: Bool)] {
        let regex: NSRegularExpression?
        do {
            regex = try NSRegularExpression(pattern: draft.titleRegex)
            DispatchQueue.main.async { regexCompileError = nil }
        } catch {
            DispatchQueue.main.async { regexCompileError = "Invalid regex: \(error.localizedDescription)" }
            regex = nil
        }
        guard let regex = regex else { return [] }
        return sampleTitles
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { line -> (String, String, Bool) in
                let ns = line as NSString
                guard let match = regex.firstMatch(
                    in: line, options: [], range: NSRange(location: 0, length: ns.length)
                ) else {
                    return (line, "(no match)", false)
                }
                guard draft.projectCaptureGroup < match.numberOfRanges else {
                    return (line, "(group out of range)", false)
                }
                let r = match.range(at: draft.projectCaptureGroup)
                guard r.location != NSNotFound else { return (line, "(empty)", false) }
                let captured = ns.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines)
                return (line, captured.isEmpty ? "(empty)" : captured, !captured.isEmpty)
            }
    }
}
