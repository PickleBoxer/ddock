import SwiftUI

/// One row in `AddonManagerView`'s list. Persistent per-row actions with a per-row busy state
/// (not a whole-window overlay) - the winning variant from this feature's prototype comparison.
struct AddonListRow: View {
    let row: AddonRow
    let projectID: DDEVProjectRecord.ID
    let addonStore: AddonStore

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            TintedIcon(systemImage: "puzzlepiece.extension.fill", tint: row.isOfficial ? .purple : .secondary, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(row.title).bold()
                    if row.isOfficial {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.secondary)
                            .font(Theme.Typography.caption)
                            .help("Officially maintained by DDEV")
                    }
                }
                Text(row.addon?.description ?? "Manually installed from \(row.installSource)")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let installed = row.installed {
                    Text("Installed \(installed.version.isEmpty ? installed.repository : installed.version)")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.success)
                }
            }
            Spacer()
            actions
                .controlSize(.small)
                .frame(minWidth: 140, alignment: .trailing)
        }
        .padding(.vertical, Theme.Spacing.sm)
        .padding(.horizontal, Theme.Spacing.lg)
    }

    @ViewBuilder
    private var actions: some View {
        if addonStore.isBusy(row, for: projectID) {
            ProgressView()
        } else if row.installed != nil {
            HStack(spacing: Theme.Spacing.sm) {
                Button("Update") { Task { await addonStore.install(row.installSource, for: projectID) } }
                    .buttonStyle(.bordered)
                    .help("Reinstall the latest version")
                Button("Remove", role: .destructive) { Task { await addonStore.remove(row, for: projectID) } }
                    .buttonStyle(.bordered)
                    .help("Remove from this project")
            }
        } else {
            Button("Install") { Task { await addonStore.install(row.installSource, for: projectID) } }
                .buttonStyle(.borderedProminent)
                .help("Install for this project")
        }
    }
}
