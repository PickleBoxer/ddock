import AppKit
import SwiftUI

/// Unified menu-bar panel content, shown via `MenuBarExtra(.window)` (declared in `DDockApp`) on
/// either click - no more left/right-click distinction. `model` is shared, injected state - see
/// `AppDelegate.projectsModel` - not owned here, so this panel and `ListView` (the window) both
/// read/refresh the same data. Design settled via a live-iterated `/prototype` - see
/// `.scratch/app-shell-simplification/issues/12-projects-status-view-redesign.md`.
struct ProjectsStatusView: View {
    let model: ListModel
    let openProjectList: () -> Void
    let openSettings: () -> Void
    let openAbout: () -> Void
    let quit: () -> Void

    @Environment(\.openWindow) private var openWindow
    @State private var openInError: OpenInServiceError?
    @State private var hovering: DDEVProject.ID?
    @State private var hoveringFooterItem: FooterItem?

    private enum FooterItem {
        case projectList, settings, about, quit
    }

    /// Vertical rhythm is symmetric top-to-bottom: title's top inset matches the footer's bottom
    /// inset (both `Theme.Spacing.md`), and the title-to-first-row gap matches the
    /// last-row-to-divider gap (both driven by `Theme.Spacing.sm`). Horizontal inset
    /// (`Theme.Spacing.md`) is set once per row/title/divider/footer item rather than stacked
    /// across a wrapping container and the item itself, so every line's text starts at the same x.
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

            footer
                .padding(.bottom, Theme.Spacing.sm)
        }
        .frame(width: 300)
        .task { await model.fetchProjects() }
        .refreshOnAppActivation { await model.fetchProjects() }
        .alert(
            "Couldn't Complete Action",
            isPresented: Binding(
                get: { model.operationTracker.anyError != nil },
                set: { isPresented in
                    if !isPresented, let id = model.operationTracker.anyError?.id {
                        model.operationTracker.clearError(for: id)
                    }
                }),
            presenting: model.operationTracker.anyError?.error
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.localizedDescription)
        }
        .alert(
            "Couldn't Complete Action",
            isPresented: Binding(
                get: { openInError != nil }, set: { if !$0 { openInError = nil } }),
            presenting: openInError
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.localizedDescription)
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.projects.isEmpty && model.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.projects.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: model.error?.symbolName ?? "shippingbox")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text(model.error?.localizedDescription ?? "No DDEV projects found")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 2) {
                ForEach(model.projects) { project in
                    row(for: project)
                }
            }
        }
    }

    /// One row per project - status icon, name, type badge, more-options menu. The row itself
    /// opens Project Detail; the trailing menu is a sibling of that `Button`, not nested inside
    /// it, so it keeps its own tap target instead of also triggering navigation. Right-click shows
    /// the same actions as the trailing menu.
    @ViewBuilder
    private func row(for project: DDEVProject) -> some View {
        HStack(spacing: 10) {
            Button {
                openProjectDetail(project)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: project.status.symbolName)
                        .foregroundStyle(project.status.tint)
                        .font(.callout)
                        .frame(width: 16)
                        .accessibilityLabel(project.status.displayName)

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

            if model.operationTracker.isPending(project.id) {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Action in progress")
            }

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

    /// Shared by the row's trailing "more options" menu and its right-click context menu.
    @ViewBuilder
    private func rowMenu(for project: DDEVProject) -> some View {
        lifecycleMenu(for: project)
        Divider()
        Button("View Project Details", systemImage: "info.circle") { openProjectDetail(project) }
        Divider()
        openInMenu(for: project)
    }

    @ViewBuilder
    private func lifecycleMenu(for project: DDEVProject) -> some View {
        let isPending = model.operationTracker.isPending(project.id)
        if project.isRunning {
            Button("Stop", systemImage: "stop.fill") { Task { await model.stop(project) } }
                .disabled(isPending)
            Button("Restart", systemImage: "arrow.clockwise") {
                Task { await model.restart(project) }
            }
            .disabled(isPending)
        } else {
            Button("Start", systemImage: "play.fill") { Task { await model.start(project) } }
                .disabled(isPending)
        }
    }

    private func openProjectDetail(_ project: DDEVProject) {
        openWindow(value: project.id)
        NSApp.activateAfterOpeningWindow()
    }

    @ViewBuilder
    private func openInMenu(for project: DDEVProject) -> some View {
        if project.isRunning, let url = project.primaryURL, !url.isEmpty {
            Button("Launch in Browser", systemImage: "safari") {
                OpenInService.openInBrowser(urlString: url)
            }
        }
        Button("Open in Terminal", systemImage: "terminal") {
            openInTerminal(path: project.approot)
        }
        Button("Open in Finder", systemImage: "folder") {
            OpenInService.openInFinder(path: project.approot)
        }
        Button("Open in Editor", systemImage: "chevron.left.forwardslash.chevron.right") {
            openInEditor(path: project.approot)
        }
    }

    private func openInTerminal(path: String) {
        do {
            try OpenInService.openInTerminal(path: path)
        } catch {
            openInError = error
        }
    }

    private func openInEditor(path: String) {
        do {
            try OpenInService.openInEditor(path: path)
        } catch {
            openInError = error
        }
    }

    /// One action per line, plain text (no icon) for everything but Quit - `Settings`/`About`/
    /// `Quit` all need a home now that there's only one menu (no more separate right-click action
    /// menu).
    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            footerRow("Project List", item: .projectList, action: openProjectList)
            footerRow("Settings", item: .settings, action: openSettings)
            footerRow("About DDock", item: .about, action: openAbout)
            Divider()
                .padding(.horizontal, Theme.Spacing.md)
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
                    Label(title, systemImage: systemImage)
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
