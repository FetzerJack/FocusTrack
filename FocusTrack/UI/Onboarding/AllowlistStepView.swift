import SwiftUI
import AppKit

struct AllowlistStepView: View {
    @ObservedObject var viewModel: AllowlistViewModel
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose apps to track")
                .font(.title.weight(.semibold))
            Text("FocusTrack only watches the apps you select here. You can change this anytime in Settings.")
                .font(.callout)
                .foregroundColor(.secondary)

            TextField("Search apps", text: $viewModel.filter)
                .textFieldStyle(.roundedBorder)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(viewModel.filteredItems) { item in
                        AppRow(item: item) { viewModel.toggle(item) }
                            .padding(.vertical, 4)
                            .padding(.horizontal, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.secondary.opacity(0.05))
                            )
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(minHeight: 200)
            .background(Color.secondary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            if viewModel.selectedBundleIds().isEmpty {
                Text("You can add apps later in Settings.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()
            HStack {
                Spacer()
                Button(action: onContinue) {
                    Text("Continue").frame(width: 120)
                }
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct AppRow: View {
    let item: AllowlistViewModel.AppItem
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(
                get: { item.selected },
                set: { _ in toggle() }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()

            iconView
                .frame(width: 32, height: 32)

            VStack(alignment: .leading) {
                Text(item.displayName).font(.callout)
                Text(item.bundleId).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
    }

    @ViewBuilder
    private var iconView: some View {
        if let data = item.iconData, let nsImage = NSImage(data: data) {
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "app")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundColor(.secondary)
        }
    }
}
