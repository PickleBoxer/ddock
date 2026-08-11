import SwiftUI

/// Lifecycle and open-in menu items for a `DDEVProject` row, shared by the list window and the
/// menu-bar panel.
enum ProjectActionMenu {
    /// Gated by `isRunning` - DDEV tolerates a redundant call, but there's no reason to offer one.
    @ViewBuilder
    static func lifecycle(for project: DDEVProject, model: ListModel) -> some View {
        let isPending = model.operationTracker.isPending(project.id)
        if project.isRunning {
            Button("Stop", systemImage: "stop.fill") { Task { await model.stop(project) } }
                .disabled(isPending)
            Button("Restart", systemImage: "arrow.clockwise") { Task { await model.restart(project) } }
                .disabled(isPending)
        } else {
            Button("Start", systemImage: "play.fill") { Task { await model.start(project) } }
                .disabled(isPending)
        }
    }

    @ViewBuilder
    static func openIn(for project: DDEVProject, openInError: Binding<OpenInServiceError?>) -> some View {
        if project.isRunning, let url = project.primaryURL, !url.isEmpty {
            Button("Launch in Browser", systemImage: "safari") {
                OpenInService.openInBrowser(urlString: url)
            }
        }
        Button("Open in Terminal", systemImage: "terminal") {
            openInError.capturingError { () throws(OpenInServiceError) in try OpenInService.openInTerminal(path: project.approot) }
        }
        Button("Open in Finder", systemImage: "folder") {
            OpenInService.openInFinder(path: project.approot)
        }
        Button("Open in Editor", systemImage: "chevron.left.forwardslash.chevron.right") {
            openInError.capturingError { () throws(OpenInServiceError) in try OpenInService.openInEditor(path: project.approot) }
        }
    }
}
