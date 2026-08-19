import AppKit
import SwiftUI

/// Menu-bar panel content. `store` is shared, injected state, so this panel and `ListView` both
/// read and refresh the same data.
struct ListMenuBarView: View {
    let store: any ProjectListing & ProjectLifecycleControlling & ProjectMaintaining
    let openProjectList: () -> Void
    let openAddonManager: () -> Void
    let openSettings: () -> Void
    let openAbout: () -> Void
    let quit: () -> Void

    @Environment(\.openWindow) private var openWindow
    @State private var openInError: LaunchError?
    @State private var pendingDelete: DDEVProject.ID?

    /// Horizontal inset is set per title/row/divider/footer item rather than on a wrapping
    /// container, so every line's text starts at the same x.
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("DDEV Projects")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Button(action: confirmPoweroffAll) {
                    Image(systemName: "power.circle")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Power Off All Projects")
                .accessibilityLabel("Power Off All Projects")
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.top, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.sm)

            content

            Divider()
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)

            tools

            Divider()
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)

            footer
                .padding(.bottom, Theme.Spacing.sm)
        }
        .frame(width: 300)
        .task { await store.fetchProjects() }
        .refreshOnAppActivation { await store.fetchProjects() }
        .operationErrorAlert(store.operationTracker)
        .operationErrorAlert(store.maintenanceOperationTracker)
        .openInErrorAlert($openInError)
        .deleteProjectConfirmation($pendingDelete, store: store)
    }

    /// A real `NSAlert`, not `.confirmationDialog` - this panel is a `MenuBarExtra` popover, not a
    /// normal window, and a SwiftUI sheet/dialog attached to it renders squeezed into its small
    /// bounds and can destabilize the popover's own open state when dismissed. `runModal()` shows
    /// a genuinely independent, on-screen alert instead.
    private func confirmPoweroffAll() {
        let alert = NSAlert()
        alert.messageText = "Power Off All Projects"
        alert.informativeText = "This stops every running DDEV project on this machine."
        alert.addButton(withTitle: "Power Off All")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn {
            openPoweroff()
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.projects.isEmpty && store.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.projects.isEmpty {
            VStack(spacing: 6) {
                Group {
                    if let error = store.error {
                        Image(systemName: error.symbolName)
                            .font(.title2)
                    } else {
                        Image("logo-ddev")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 20, height: 20)
                    }
                }
                .foregroundStyle(.secondary)
                Text(store.error?.localizedDescription ?? "No DDEV projects found")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let threshold = MenuBarListPreferences.projectListCollapseThreshold
            let visibleProjects = store.projects.prefix(threshold)
            let remainingCount = store.projects.count - visibleProjects.count
            VStack(spacing: 2) {
                ForEach(visibleProjects) { project in
                    ProjectRow(
                        project: project,
                        store: store,
                        openInError: $openInError,
                        pendingDelete: $pendingDelete,
                        onSelect: { openProjectDetail(project) }
                    )
                }
                if remainingCount > 0 {
                    MenuFooterRow(title: "List Projects", trailingSystemImage: "chevron.right", action: openProjectList)
                }
            }
        }
    }

    private func openProjectDetail(_ project: DDEVProject) {
        openWindow(value: project.id)
        NSApp.activateAfterOpeningWindow()
    }

    private var tools: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("DDEV Tools")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.sm)

            MenuFooterRow(title: "TUI Dashboard", systemImage: "square.grid.2x2", action: openTUI)
            MenuFooterRow(
                title: "Self-Upgrade DDEV", systemImage: "arrow.triangle.2.circlepath", action: openSelfUpgrade
            )
            MenuFooterRow(
                title: "Port Diagnose", systemImage: "network.badge.shield.half.filled", action: openPortDiagnose
            )
        }
        .font(.callout)
    }

    private func openTUI() {
        Task {
            await $openInError.capturingError { () async throws(LaunchError) in
                try await TerminalLauncher.open(runningCommand: DDEVTerminalCommand.tui, at: URL.homeDirectory.path)
            }
        }
    }

    private func openSelfUpgrade() {
        Task {
            await $openInError.capturingError { () async throws(LaunchError) in
                try await TerminalLauncher.open(runningCommand: DDEVTerminalCommand.selfUpgrade, at: URL.homeDirectory.path)
            }
        }
    }

    private func openPortDiagnose() {
        Task {
            await $openInError.capturingError { () async throws(LaunchError) in
                try await TerminalLauncher.open(runningCommand: DDEVTerminalCommand.portDiagnose, at: URL.homeDirectory.path)
            }
        }
    }

    private func openPoweroff() {
        Task {
            await $openInError.capturingError { () async throws(LaunchError) in
                try await TerminalLauncher.open(runningCommand: DDEVTerminalCommand.poweroff, at: URL.homeDirectory.path)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuFooterRow(title: "Project List", action: openProjectList)
            MenuFooterRow(title: "Add-ons", systemImage: "puzzlepiece.extension", action: openAddonManager)
            MenuFooterRow(title: "Settings", action: openSettings)
            MenuFooterRow(title: "About DDock", action: openAbout)
            Divider()
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
            MenuFooterRow(title: "Quit DDock", systemImage: "power", action: quit)
        }
        .font(.callout)
        .buttonStyle(.plain)
    }
}
