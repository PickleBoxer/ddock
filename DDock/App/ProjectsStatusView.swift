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

    @State private var openInError: OpenInServiceError?
    @State private var hovering: DDEVProject.ID?

    var body: some View {
        VStack(spacing: 0) {
            Text("DDEV Projects")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Spacing.md)

            Divider()

            content
                .frame(minHeight: 160, maxHeight: 220)

            Divider()

            footer
        }
        .frame(width: 300)
        .containerBackground(Theme.Materials.window, for: .window)
        .onAppear { Task { await model.fetchProjects() } }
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
            isPresented: Binding(get: { openInError != nil }, set: { if !$0 { openInError = nil } }),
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
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.projects) { project in
                        row(for: project)
                    }
                }
                .padding(Theme.Spacing.sm)
            }
        }
    }

    /// One row per project - status indicator, name, type badge. Right-click for lifecycle
    /// actions and Open-in, same as `ListView`'s row menu.
    @ViewBuilder
    private func row(for project: DDEVProject) -> some View {
        HStack(spacing: 10) {
            Group {
                if model.operationTracker.isPending(project.id) {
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

            Text(project.type.uppercased())
                .font(Theme.Typography.badge)
                .foregroundStyle(.secondary)
        }
        .padding(Theme.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.md)
                .fill(hovering == project.id ? Color.gray.opacity(0.15) : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 ? project.id : nil }
        .contextMenu {
            lifecycleMenu(for: project)
            Divider()
            openInMenu(for: project)
        }
    }

    @ViewBuilder
    private func lifecycleMenu(for project: DDEVProject) -> some View {
        let isPending = model.operationTracker.isPending(project.id)
        if project.isRunning {
            Button("Stop") { Task { await model.stop(project) } }
                .disabled(isPending)
            Button("Restart") { Task { await model.restart(project) } }
                .disabled(isPending)
        } else {
            Button("Start") { Task { await model.start(project) } }
                .disabled(isPending)
        }
    }

    @ViewBuilder
    private func openInMenu(for project: DDEVProject) -> some View {
        if project.isRunning, let url = project.primaryURL, !url.isEmpty {
            Button("Launch in Browser") { OpenInService.openInBrowser(urlString: url) }
        }
        Button("Open in Terminal") { openInTerminal(path: project.approot) }
        Button("Open in Finder") { OpenInService.openInFinder(path: project.approot) }
        Button("Open in Editor") { openInEditor(path: project.approot) }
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

    /// Primary action plus icon buttons for the rest - `Settings`/`About`/`Quit` all need a home
    /// now that there's only one menu (no more separate right-click action menu).
    private var footer: some View {
        HStack(spacing: 8) {
            Button("Project List", action: openProjectList)
                .buttonStyle(.bordered)
            Spacer()
            Button(action: openSettings) {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings")
            Button(action: openAbout) {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.borderless)
            .help("About DDock")
            Divider().frame(height: 16)
            Button(action: quit) {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help("Quit DDock")
        }
        .padding(Theme.Spacing.md)
    }
}
