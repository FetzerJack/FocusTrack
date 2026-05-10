import SwiftUI
import AppKit

struct SummaryView: View {
    @ObservedObject var viewModel: MainWindowViewModel

    private var filteredProjectRows: [MainWindowViewModel.ProjectRow] {
        guard let id = viewModel.selectedProjectId else { return viewModel.projectRows }
        return viewModel.projectRows.filter { $0.projectId == id }
    }

    /// Total seconds for the header. Narrows to the filtered project when
    /// one is selected; otherwise the range-wide total.
    private var displayTotalSeconds: TimeInterval {
        if viewModel.selectedProjectId != nil {
            return filteredProjectRows.map(\.seconds).reduce(0, +)
        }
        return viewModel.totalSeconds
    }

    private var displaySessionCount: Int {
        guard let pid = viewModel.selectedProjectId else { return viewModel.sessionCount }
        return viewModel.sessionsForRange.filter { $0.projectId == pid }.count
    }

    private var displayProjectCount: Int {
        if viewModel.selectedProjectId != nil { return filteredProjectRows.count }
        return viewModel.projectRows.filter { $0.projectId != nil }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                headerStats
                projectCard
                appCard
            }
            .padding(24)
        }
    }

    // MARK: - Header

    private var headerStats: some View {
        HStack(spacing: 32) {
            stat(label: "Total tracked", value: DurationFormatter.format(displayTotalSeconds))
            stat(label: "Projects", value: "\(displayProjectCount)")
            stat(label: "Sessions", value: "\(displaySessionCount)")
            Spacer()
        }
    }

    private func stat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
            Text(value)
                .font(.title2.weight(.semibold).monospacedDigit())
        }
    }

    // MARK: - Project breakdown

    private var projectCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("By Project")
                .font(.headline)
            if filteredProjectRows.isEmpty {
                emptyState("No tracked time in this range")
            } else {
                ForEach(filteredProjectRows) { row in
                    Button { viewModel.selectedProjectId = row.projectId } label: {
                        ProjectRowView(row: row)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(viewModel.selectedProjectId == row.projectId
                                          ? Color.accentColor.opacity(0.12)
                                          : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 10).fill(.regularMaterial))
    }

    // MARK: - App breakdown

    private var appCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("By App")
                .font(.headline)
            if viewModel.appRows.isEmpty {
                emptyState("No app activity in this range")
            } else {
                ForEach(viewModel.appRows) { row in
                    HStack(spacing: 10) {
                        AppIconView(data: row.iconData)
                            .frame(width: 24, height: 24)
                        Text(row.displayName)
                            .font(.callout)
                        Spacer()
                        ProgressBar(percentage: row.percentage)
                            .frame(width: 120, height: 6)
                        Text(DurationFormatter.format(row.seconds))
                            .font(.callout.monospacedDigit())
                            .foregroundColor(.secondary)
                            .frame(width: 80, alignment: .trailing)
                        Text("\(Int((row.percentage * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                            .frame(width: 36, alignment: .trailing)
                    }
                    .padding(.vertical, 4)
                    Divider()
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 10).fill(.regularMaterial))
    }

    private func emptyState(_ msg: String) -> some View {
        Text(msg)
            .font(.callout)
            .foregroundColor(.secondary)
            .padding(.vertical, 12)
    }
}

private struct ProjectRowView: View {
    let row: MainWindowViewModel.ProjectRow

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
            Text(row.name)
                .font(.callout)
            Spacer()
            ProgressBar(percentage: row.percentage)
                .frame(width: 120, height: 6)
            Text(DurationFormatter.format(row.seconds))
                .font(.callout.monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: 80, alignment: .trailing)
            Text("\(Int((row.percentage * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: 36, alignment: .trailing)
        }
    }

    private var color: Color {
        if let hex = row.colorHex, let c = Color(hex: hex) { return c }
        return Color.secondary.opacity(0.4)
    }
}

struct ProgressBar: View {
    let percentage: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.18))
                Capsule().fill(Color.accentColor)
                    .frame(width: max(2, geo.size.width * CGFloat(percentage)))
            }
        }
    }
}

struct AppIconView: View {
    let data: Data?

    var body: some View {
        if let data, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "app").resizable().aspectRatio(contentMode: .fit).foregroundColor(.secondary)
        }
    }
}
