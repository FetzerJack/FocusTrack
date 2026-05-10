import SwiftUI

struct SidebarView: View {
    @ObservedObject var viewModel: MainWindowViewModel
    @State private var customRangeSheetVisible = false

    var body: some View {
        List {
            Section("Range") {
                ForEach(DateRangePreset.allCases) { preset in
                    Button {
                        if preset == .custom {
                            customRangeSheetVisible = true
                        } else {
                            viewModel.rangePreset = preset
                        }
                    } label: {
                        HStack {
                            Label(preset.label, systemImage: icon(for: preset))
                            Spacer()
                            if viewModel.rangePreset == preset {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            Section("View") {
                ForEach(MainWindowViewModel.Tab.allCases) { tab in
                    Button {
                        viewModel.tab = tab
                    } label: {
                        HStack {
                            Label(tab.label, systemImage: icon(for: tab))
                            Spacer()
                            if viewModel.tab == tab {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            Section {
                if viewModel.projectRows.isEmpty {
                    Text("No projects in range")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.projectRows) { row in
                        Button {
                            viewModel.selectedProjectId =
                                (viewModel.selectedProjectId == row.projectId) ? nil : row.projectId
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(swatchColor(for: row))
                                    .frame(width: 10, height: 10)
                                Text(row.name)
                                    .lineLimit(1)
                                Spacer()
                                Text(DurationFormatter.format(row.seconds))
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(
                            viewModel.selectedProjectId == row.projectId
                                ? Color.accentColor.opacity(0.16)
                                : Color.clear
                        )
                    }
                }
            } header: {
                HStack {
                    Text("Projects")
                    Spacer()
                    if viewModel.selectedProjectId != nil {
                        Button("Clear") { viewModel.selectedProjectId = nil }
                            .buttonStyle(.borderless)
                            .controlSize(.small)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 220, idealWidth: 240, maxWidth: 280)
        .sheet(isPresented: $customRangeSheetVisible) {
            CustomRangeSheet(
                start: $viewModel.customStart,
                end: $viewModel.customEnd,
                onCancel: { customRangeSheetVisible = false },
                onApply: {
                    viewModel.rangePreset = .custom
                    customRangeSheetVisible = false
                }
            )
        }
    }

    private func icon(for preset: DateRangePreset) -> String {
        switch preset {
        case .today: return "sun.max"
        case .yesterday: return "moon"
        case .thisWeek: return "calendar"
        case .last7Days: return "calendar.badge.clock"
        case .thisMonth: return "calendar.day.timeline.left"
        case .custom: return "slider.horizontal.3"
        }
    }

    private func icon(for tab: MainWindowViewModel.Tab) -> String {
        switch tab {
        case .summary: return "chart.bar"
        case .timeline: return "rectangle.split.3x1"
        case .unattributed: return "questionmark.folder"
        }
    }

    private func swatchColor(for row: MainWindowViewModel.ProjectRow) -> Color {
        if let hex = row.colorHex, let c = Color(hex: hex) { return c }
        return Color.secondary.opacity(0.4)
    }
}

private struct CustomRangeSheet: View {
    @Binding var start: Date
    @Binding var end: Date
    let onCancel: () -> Void
    let onApply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Custom range")
                .font(.title3.weight(.semibold))
            DatePicker("From", selection: $start, displayedComponents: .date)
            DatePicker("To", selection: $end, in: start..., displayedComponents: .date)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Apply", action: onApply)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}
