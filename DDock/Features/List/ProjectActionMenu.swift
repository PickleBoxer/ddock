import SwiftUI

/// Lifecycle and open-in menu items for a `DDEVProjectRecord` row, shared by the list window and the
/// menu-bar panel.
enum ProjectActionMenu {
    /// Gated by `isRunning` - DDEV tolerates a redundant call, but there's no reason to offer one.
    @ViewBuilder
    static func lifecycle(for project: DDEVProjectRecord, store: any ProjectLifecycleControlling) -> some View {
        let isPending = store.operationTracker.isPending(project.id)
        if project.isRunning {
            Button("Stop", systemImage: "stop.fill") { Task { await store.stop(for: project.id) } }
                .disabled(isPending)
            Button("Restart", systemImage: "arrow.triangle.2.circlepath") { Task { await store.restart(for: project.id) } }
                .disabled(isPending)
        } else {
            Button("Start", systemImage: "play.fill") { Task { await store.start(for: project.id) } }
                .disabled(isPending)
        }
    }

    /// Browser/share stay at the parent level (see `OpenInActionSet.Kind.opensInSubmenu`); the
    /// rest collapse into an "Open In" submenu.
    @ViewBuilder
    static func openIn(for project: DDEVProjectRecord, store: any ProjectMaintaining, openInError: Binding<LaunchError?>) -> some View {
        let kinds = OpenInActionSet.kinds(for: project)
        OpenInActionSet.menuItems(
            for: project, kinds: kinds.filter { !$0.opensInSubmenu }, shareProviderAvailability: store.shareProviderAvailability, openInError: openInError
        )
        let submenuKinds = kinds.filter(\.opensInSubmenu)
        if !submenuKinds.isEmpty {
            Menu("Open In", systemImage: "arrow.up.forward.app") {
                OpenInActionSet.menuItems(
                    for: project, kinds: submenuKinds, shareProviderAvailability: store.shareProviderAvailability, openInError: openInError
                )
            }
        }
    }

    /// Each diagnostic just prints text meant to be read, so it's handed to the user's terminal
    /// rather than captured - the same treatment `config`/`describe` already get. Diagnose and
    /// Compose Config were confirmed live not to need the project running; the other three
    /// diagnostics silently auto-start it if it isn't, so they're gated instead.
    @ViewBuilder
    static func debug(for project: DDEVProjectRecord, store: any ProjectMaintaining, openInError: Binding<LaunchError?>) -> some View {
        Menu("Debug", systemImage: "stethoscope") {
            xdebugMenuItem(for: project, store: store)
            Divider()
            debugButton("Diagnose", command: DDEVTerminalCommand.ProjectDiagnostic.diagnose, project: project, openInError: openInError)
            debugButton("Xdebug Diagnose", command: DDEVTerminalCommand.ProjectDiagnostic.xdebugDiagnose, project: project, requiresRunning: true, openInError: openInError)
            debugButton("Mutagen Diagnose", command: DDEVTerminalCommand.ProjectDiagnostic.mutagenDiagnose, project: project, requiresRunning: true, openInError: openInError)
            debugButton("TLS Diagnose", command: DDEVTerminalCommand.ProjectDiagnostic.tlsDiagnose, project: project, requiresRunning: true, openInError: openInError)
            debugButton("Compose Config", command: DDEVTerminalCommand.ProjectDiagnostic.composeConfig, project: project, openInError: openInError)
        }
    }

    /// A `Toggle`, not a `Button`, so the menu shows Xdebug's actual state via its checkmark rather
    /// than acting blind - this pays for a `status` check (`.task` fires it each time the Debug
    /// submenu opens), same as Project Detail's own toggle. Skipped entirely while stopped: `ddev
    /// xdebug status` itself silently auto-starts the project, so merely opening this menu must not
    /// trigger it - the toggle just shows disabled/unchecked instead.
    @ViewBuilder
    private static func xdebugMenuItem(for project: DDEVProjectRecord, store: any ProjectMaintaining) -> some View {
        Group {
            if project.isRunning && store.isLoadingXdebugStatus(for: project.id) {
                Text("Checking Xdebug Status…")
            } else {
                Toggle("Xdebug" + (project.isRunning ? "" : RunningRequirement.menuTitleSuffix), isOn: Binding(
                    get: { store.xdebugEnabled(for: project.id) },
                    set: { _ in Task { await store.toggleXdebug(for: project.id, approot: project.approot) } }
                ))
                .disabled(!project.isRunning)
            }
        }
        .task {
            guard project.isRunning else { return }
            await store.fetchXdebugStatus(for: project.id, approot: project.approot)
        }
    }

    private static func debugButton(
        _ title: String, command: String, project: DDEVProjectRecord, requiresRunning: Bool = false, openInError: Binding<LaunchError?>
    ) -> some View {
        let isDisabled = requiresRunning && !project.isRunning
        return Button(title + (isDisabled ? RunningRequirement.menuTitleSuffix : "")) {
            Task {
                await openInError.capturingError { () async throws(LaunchError) in
                    try await TerminalLauncher.open(runningCommand: command, at: project.approot)
                }
            }
        }
        .disabled(isDisabled)
    }

    /// Only stages the confirmation - the caller owns `pendingDelete`'s dialog since it needs its
    /// own window/view context.
    @ViewBuilder
    static func maintenance(for project: DDEVProjectRecord, pendingDelete: Binding<DDEVProjectRecord.ID?>) -> some View {
        Button("Delete Project…", systemImage: "trash", role: .destructive) {
            pendingDelete.wrappedValue = project.id
        }
    }

    /// The full per-row menu: info, lifecycle, debug, open-in, copy, and maintenance sections in
    /// that order. Shared by the List window's row context menu and the menu-bar panel's per-row
    /// menu, which previously composed this same sequence byte-for-byte independently.
    ///
    /// `onSelectDetail` opens this row's Project Detail window - the List window no longer opens
    /// it as a side effect of `Table` selection (that made arrow-key navigation open a window on
    /// every keystroke), so the context menu needs its own explicit entry for parity with the
    /// menu-bar panel's row-tap and the List's "Project Info" row action.
    @ViewBuilder
    static func rowMenu(
        for project: DDEVProjectRecord,
        store: ProjectListStore,
        openInError: Binding<LaunchError?>,
        pendingDelete: Binding<DDEVProjectRecord.ID?>,
        onSelectDetail: @escaping () -> Void
    ) -> some View {
        Button("Project Info", systemImage: "info.circle", action: onSelectDetail)
        Divider()
        lifecycle(for: project, store: store)
        Divider()
        debug(for: project, store: store, openInError: openInError)
        Divider()
        openIn(for: project, store: store, openInError: openInError)
        Divider()
        copy(for: project)
        Divider()
        maintenance(for: project, pendingDelete: pendingDelete)
    }

    /// Copies `location`, not `approot` - the shortened path is what the row actually shows.
    @ViewBuilder
    static func copy(for project: DDEVProjectRecord) -> some View {
        Button {
            NSPasteboard.copy(project.location)
        } label: {
            Label("Copy Location", systemImage: "doc.on.doc")
        }
        if let url = project.primaryURL, !url.isEmpty {
            Button {
                NSPasteboard.copy(url)
            } label: {
                Label("Copy Domain", systemImage: "doc.on.doc")
            }
        }
    }
}
