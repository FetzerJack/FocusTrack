import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MainContentView: View {
    @ObservedObject var viewModel: MainWindowViewModel
    let onOpenSettings: () -> Void
    @State private var lastErrorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            if !viewModel.isAXTrusted {
                PermissionBanner()
            }
            toolbar
            Divider()
            HStack(spacing: 0) {
                SidebarView(viewModel: viewModel)
                Divider()
                tabContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .onAppear { viewModel.startObserving() }
        .onDisappear { viewModel.stopObserving() }
        .alert("Couldn't export", isPresented: errorBinding) {
            Button("OK") { lastErrorMessage = nil }
        } message: {
            Text(lastErrorMessage ?? "")
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { lastErrorMessage != nil },
            set: { if !$0 { lastErrorMessage = nil } }
        )
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 8) {
            Spacer()
            Menu {
                Button("Per-Session CSV…") { exportPerSession() }
                Button("Daily Rollup CSV…") { exportDailyRollup() }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Button(action: onOpenSettings) {
                Label("Settings", systemImage: "gearshape")
            }
            .buttonStyle(.borderless)
        }
        .controlSize(.regular)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial)
    }

    // MARK: - Tab body

    @ViewBuilder
    private var tabContent: some View {
        switch viewModel.tab {
        case .summary: SummaryView(viewModel: viewModel)
        case .timeline: TimelineView(viewModel: viewModel)
        case .unattributed: UnattributedView(viewModel: viewModel)
        }
    }

    // MARK: - Export

    private func exportPerSession() {
        runExport(suggestedName: SessionCSVExporter.suggestedFilename(range: viewModel.resolvedRange)) { url in
            try SessionCSVExporter(dbQueue: viewModel.dbQueueForWrites).export(range: viewModel.resolvedRange, to: url)
        }
    }

    private func exportDailyRollup() {
        runExport(suggestedName: DailyRollupCSVExporter.suggestedFilename(range: viewModel.resolvedRange)) { url in
            try DailyRollupCSVExporter(dbQueue: viewModel.dbQueueForWrites).export(range: viewModel.resolvedRange, to: url)
        }
    }

    private func runExport(suggestedName: String, _ writer: (URL) throws -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try writer(url) }
        catch { lastErrorMessage = error.localizedDescription }
    }
}
