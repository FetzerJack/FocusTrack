import SwiftUI

struct PopoverContentView: View {
    @ObservedObject var viewModel: PopoverViewModel
    let onOpenMainWindow: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            totalLine
            stackedBar
            projectList
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 320)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Today")
                .font(.headline)
            Spacer()
            statusPill
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        switch viewModel.statusPill {
        case .active:
            pill(text: "Active", systemImage: "circle.fill", tint: .green)
        case .idle:
            pill(text: "Idle", systemImage: "circle", tint: .secondary)
        case .permissionRequired:
            pill(text: "Permission Required",
                 systemImage: "exclamationmark.triangle.fill",
                 tint: .orange)
        }
    }

    private func pill(text: String, systemImage: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .imageScale(.small)
            Text(text)
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(tint.opacity(0.12)))
    }

    // MARK: - Total

    private var totalLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(DurationFormatter.format(viewModel.totalSeconds))
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .monospacedDigit()
            Text("tracked")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Stacked bar

    private var stackedBar: some View {
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(viewModel.rows) { row in
                    Rectangle()
                        .fill(color(for: row))
                        .frame(width: max(2, geo.size.width * CGFloat(row.percentage)))
                }
            }
        }
        .frame(height: 6)
        .clipShape(Capsule())
        .background(Capsule().fill(.tertiary).opacity(0.4))
    }

    // MARK: - List

    private var projectList: some View {
        VStack(alignment: .leading, spacing: 4) {
            if viewModel.rows.isEmpty {
                Text("No tracked time today.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                ForEach(viewModel.rows) { row in
                    HStack(alignment: .center, spacing: 10) {
                        Circle()
                            .fill(color(for: row))
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.projectName)
                                .font(.callout)
                                .foregroundStyle(row.colorHex == nil ? .secondary : .primary)
                            if let appName = row.appName {
                                Text(appName)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(DurationFormatter.format(row.seconds))
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text("\(Int((row.percentage * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .frame(width: 36, alignment: .trailing)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Button(action: onOpenMainWindow) {
                Label("Main Window", systemImage: "macwindow")
                    .frame(maxWidth: .infinity)
            }
            Button(action: onOpenSettings) {
                Label("Settings", systemImage: "gearshape")
                    .frame(maxWidth: .infinity)
            }
        }
        .controlSize(.regular)
        .buttonStyle(.bordered)
    }

    private func color(for row: PopoverViewModel.Row) -> Color {
        if let hex = row.colorHex, let c = Color(hex: hex) { return c }
        return Color.secondary.opacity(0.4)
    }
}
