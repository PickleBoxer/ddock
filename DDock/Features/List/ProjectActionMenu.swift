import SwiftUI

/// Lifecycle and open-in menu items for a `DDEVProject` row, shared by the list window and the
/// menu-bar panel.
enum ProjectActionMenu {
    /// Gated by `isRunning` - DDEV tolerates a redundant call, but there's no reason to offer one.
    @ViewBuilder
    static func lifecycle(for project: DDEVProject, store: any ProjectLifecycleControlling) -> some View {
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

    @ViewBuilder
    static func openIn(for project: DDEVProject, openInError: Binding<LaunchError?>) -> some View {
        OpenInActionSet.menuItems(for: project, openInError: openInError)
    }

    /// Each diagnostic just prints text meant to be read, so it's handed to the user's terminal
    /// rather than captured - the same treatment `config`/`describe` already get.
    @ViewBuilder
    static func debug(for project: DDEVProject, openInError: Binding<LaunchError?>) -> some View {
        Menu("Debug", systemImage: "stethoscope") {
            debugButton("Diagnose", command: DDEVTerminalCommand.ProjectDiagnostic.diagnose, project: project, openInError: openInError)
            debugButton("Xdebug Diagnose", command: DDEVTerminalCommand.ProjectDiagnostic.xdebugDiagnose, project: project, openInError: openInError)
            debugButton("Mutagen Diagnose", command: DDEVTerminalCommand.ProjectDiagnostic.mutagenDiagnose, project: project, openInError: openInError)
            debugButton("TLS Diagnose", command: DDEVTerminalCommand.ProjectDiagnostic.tlsDiagnose, project: project, openInError: openInError)
            debugButton("Compose Config", command: DDEVTerminalCommand.ProjectDiagnostic.composeConfig, project: project, openInError: openInError)
        }
    }

    private static func debugButton(
        _ title: String, command: String, project: DDEVProject, openInError: Binding<LaunchError?>
    ) -> some View {
        Button(title) {
            openInError.capturingError { () throws(LaunchError) in
                try TerminalLauncher.open(runningCommand: command, at: project.approot)
            }
        }
    }

    /// Xdebug's toggle needs no known state to act correctly (`ddev xdebug toggle` always flips
    /// it), so it's offered here without reflecting current status - unlike Project Detail's
    /// toggle, which has already paid for a `status` check. Delete only stages the confirmation;
    /// the caller owns `pendingDelete`'s dialog since it needs its own window/view context.
    @ViewBuilder
    static func maintenance(for project: DDEVProject, store: any ProjectMaintaining, pendingDelete: Binding<DDEVProject.ID?>) -> some View {
        Button("Toggle Xdebug", systemImage: "ladybug") {
            Task { await store.toggleXdebug(for: project.id, approot: project.approot) }
        }
        Button("Delete Project…", systemImage: "trash", role: .destructive) {
            pendingDelete.wrappedValue = project.id
        }
    }

    /// Copies `location`, not `approot` - the shortened path is what the row actually shows.
    @ViewBuilder
    static func copy(for project: DDEVProject) -> some View {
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
