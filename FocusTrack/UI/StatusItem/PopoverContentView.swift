import SwiftUI

struct PopoverContentView: View {
    @ObservedObject var viewModel: PopoverViewModel
    let onOpenMainWindow: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            totalLine
            stackedBar
            projectList
            Divider()
            buttonRow
        }
        .padding(16)
        .frame(width: 320)
    }

    // MARK: - Header

    private var header: some View {
        HStack {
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
            Label("Active", systemImage: "circle.fill")
                .foregroundColor(.green)
                .labelStyle(.titleAndIcon)
                .font(.caption)
        case .idle:
            Label("Idle", systemImage: "circle")
                .foregroundColor(.secondary)
                .labelStyle(.titleAndIcon)
                .font(.caption)
        case .permissionRequired:
            Label("Permission Required", systemImage: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
                .labelStyle(.titleAndIcon)
                .font(.caption)
        }
    }

    // MARK: - Total

    private var totalLine: some View {
        Text("\(DurationFormatter.format(viewModel.totalSeconds)) tracked")
            .font(.title2.weight(.semibold))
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
        .frame(height: 8)
        .clipShape(Capsule())
        .opacity(viewModel.rows.isEmpty ? 0.15 : 1)
        .background(
            Capsule().fill(Color.secondary.opacity(0.15))
        )
    }

    // MARK: - List

    private var projectList: some View {
        VStack(alignment: .leading, spacing: 6) {
            if viewModel.rows.isEmpty {
                Text("No tracked time today.")
                    .font(.callout)
                    .foregroundColor(.secondary)
            } else {
                ForEach(viewModel.rows) { row in
                    HStack(alignment: .center, spacing: 8) {
                        Circle()
                            .fill(color(for: row))
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.projectName)
                                .font(.callout)
                                .foregroundColor(row.colorHex == nil ? .secondary : .primary)
                            if let appName = row.appName {
                                Text(appName)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        Text(DurationFormatter.format(row.seconds))
                            .font(.callout.monospacedDigit())
                            .foregroundColor(.secondary)
                        Text("\(Int((row.percentage * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                            .frame(width: 36, alignment: .trailing)
                    }
                }
            }
        }
    }

    // MARK: - Buttons

    private var buttonRow: some View {
        HStack {
            Button("Open Main Window", action: onOpenMainWindow)
            Spacer()
            Button("Settings", action: onOpenSettings)
        }
        .buttonStyle(.bordered)
    }

    private func color(for row: PopoverViewModel.Row) -> Color {
        if let hex = row.colorHex, let c = Color(hex: hex) { return c }
        return Color.secondary.opacity(0.4)
    }
}
