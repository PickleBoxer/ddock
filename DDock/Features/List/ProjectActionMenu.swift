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
            Button("Restart", systemImage: "arrow.clockwise") { Task { await store.restart(for: project.id) } }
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
}
