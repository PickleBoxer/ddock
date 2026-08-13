import AppKit
import SwiftUI

/// Menu-bar panel content. `store` is shared, injected state, so this panel and `ListView` both
/// read and refresh the same data.
struct ListMenuBarView: View {
    let store: any ProjectListing & ProjectLifecycleControlling & ProjectMaintaining
    let openProjectList: () -> Void
    let openSettings: () -> Void
    let openAbout: () -> Void
    let quit: () -> Void

    @Environment(\.openWindow) private var openWindow
    @State private var openInError: LaunchError?
    @State private var pendingDelete: DDEVProject.ID?
    @State private var hovering: DDEVProject.ID?
    @State private var hoveringFooterItem: FooterItem?

    private enum FooterItem {
        case tui, selfUpgrade, portDiagnose, poweroff, projectList, settings, about, quit
    }

    /// Horizontal inset is set per title/row/divider/footer item rather than on a wrapping
    /// container, so every line's text starts at the same x.
    var body: some View {
        VStack(spacing: 0) {
            Text("DDEV Projects")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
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
            VStack(spacing: 2) {
                ForEach(store.projects) { project in
                    row(for: project)
                }
            }
        }
    }

    /// The trailing menu is a sibling of the row's `Button`, not nested inside it, so it keeps its
    /// own tap target instead of also triggering navigation.
    @ViewBuilder
    private func row(for project: DDEVProject) -> some View {
        HStack(spacing: 10) {
            Button {
                openProjectDetail(project)
            } label: {
                HStack(spacing: 10) {
                    Group {
                        if store.operationTracker.isPending(project.id) {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityLabel("Action in progress")
                        } else {
                            Image(systemName: project.status.symbolName)
                                .foregroundStyle(project.status.tint)
                                .font(.callout)
                                .accessibilityLabel(project.status.displayName)
                        }
                    }
                    .frame(width: 16)

                    Text(project.name)
                        .font(Theme.Typography.body.weight(.medium))

                    Spacer()

                    ProjectTypeBadge(type: project.type, size: .compact)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("View project details")
            .accessibilityLabel("View details for \(project.name)")

            Menu {
                rowMenu(for: project)
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 20)
            .help("More options")
            .accessibilityLabel("More options for \(project.name)")
        }
        .padding(.vertical, Theme.Spacing.sm)
        .padding(.horizontal, Theme.Spacing.md - Theme.Spacing.sm)
        .background(
            hovering == project.id ? Color.gray.opacity(0.15) : .clear,
            in: .rect(cornerRadius: Theme.Radius.lg)
        )
        .padding(.horizontal, Theme.Spacing.sm)
        .contentShape(Rectangle())
        .onHover { hovering = $0 ? project.id : nil }
        .contextMenu {
            rowMenu(for: project)
        }
    }

    @ViewBuilder
    private func rowMenu(for project: DDEVProject) -> some View {
        ProjectActionMenu.lifecycle(for: project, store: store)
        Divider()
        ProjectActionMenu.debug(for: project, openInError: $openInError)
        Divider()
        ProjectActionMenu.openIn(for: project, openInError: $openInError)
        Divider()
        ProjectActionMenu.copy(for: project)
        Divider()
        ProjectActionMenu.maintenance(for: project, store: store, pendingDelete: $pendingDelete)
    }

    private func openProjectDetail(_ project: DDEVProject) {
        openWindow(value: project.id)
        NSApp.activateAfterOpeningWindow()
    }

    private var tools: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Tools")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xs)

            footerRow("TUI Dashboard", systemImage: "square.grid.2x2", item: .tui, action: openTUI)
            footerRow(
                "Self-Upgrade DDEV", systemImage: "arrow.triangle.2.circlepath", item: .selfUpgrade,
                action: openSelfUpgrade
            )
            footerRow(
                "Port Diagnose", systemImage: "network.badge.shield.half.filled", item: .portDiagnose,
                action: openPortDiagnose
            )
            footerRow("Power Off All Projects", systemImage: "power.circle", item: .poweroff, action: openPoweroff)
        }
        .font(.callout)
        .buttonStyle(.plain)
    }

    private func openTUI() {
        $openInError.capturingError { () throws(LaunchError) in
            try TerminalLauncher.open(runningCommand: DDEVTerminalCommand.tui, at: URL.homeDirectory.path)
        }
    }

    private func openSelfUpgrade() {
        $openInError.capturingError { () throws(LaunchError) in
            try TerminalLauncher.open(runningCommand: DDEVTerminalCommand.selfUpgrade, at: URL.homeDirectory.path)
        }
    }

    private func openPortDiagnose() {
        $openInError.capturingError { () throws(LaunchError) in
            try TerminalLauncher.open(runningCommand: DDEVTerminalCommand.portDiagnose, at: URL.homeDirectory.path)
        }
    }

    private func openPoweroff() {
        $openInError.capturingError { () throws(LaunchError) in
            try TerminalLauncher.open(runningCommand: DDEVTerminalCommand.poweroff, at: URL.homeDirectory.path)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            footerRow("Project List", item: .projectList, action: openProjectList)
            footerRow("Settings", item: .settings, action: openSettings)
            footerRow("About DDock", item: .about, action: openAbout)
            Divider()
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
            footerRow("Quit DDock", systemImage: "power", item: .quit, action: quit)
        }
        .font(.callout)
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func footerRow(
        _ title: String, systemImage: String? = nil, item: FooterItem, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Group {
                if let systemImage {
                    Label {
                        Text(title)
                    } icon: {
                        Image(systemName: systemImage)
                            .fontWeight(.semibold)
                    }
                } else {
                    Text(title)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Theme.Spacing.xs)
            .padding(.horizontal, Theme.Spacing.md - Theme.Spacing.sm)
            .background(
                hoveringFooterItem == item ? Color.gray.opacity(0.15) : .clear,
                in: .rect(cornerRadius: Theme.Radius.lg)
            )
            .contentShape(Rectangle())
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .onHover { hoveringFooterItem = $0 ? item : nil }
    }
}
