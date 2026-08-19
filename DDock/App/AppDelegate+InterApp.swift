import AppKit
import SwiftUI

extension AppDelegate {
    /// Receives the Finder Sync extension's forwarded `ddock://finder-action` URLs.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            handleFinderAction(url)
        }
    }

    private func handleFinderAction(_ url: URL) {
        guard let (action, path) = FinderAction.parse(url) else { return }

        switch action {
        case .config:
            Task {
                do {
                    try await TerminalLauncher.open(runningCommand: DDEVTerminalCommand.config, at: path)
                } catch {
                    presentError(error)
                }
            }
        case .info:
            Task { await handleInfoAction(path: path) }
        case .delete:
            Task { await handleDeleteAction(path: path) }
        }
    }

    /// Falls back to `ddev describe` if the folder isn't yet known to `ddev list`.
    private func handleInfoAction(path: String) async {
        do {
            if let project = await projectStore.project(withApproot: path) {
                openWindow?(id: WindowID.projectDetail, value: project.id)
                NSApp.activateAfterOpeningWindow()
            } else if let error = projectStore.error {
                presentError(error)
            } else {
                try await TerminalLauncher.open(runningCommand: DDEVTerminalCommand.describe, at: path)
            }
        } catch {
            presentError(error)
        }
    }

    /// `AppDelegate` has no view of its own to host `deleteProjectConfirmation`'s dialog, so this
    /// opens Project Detail - already the destination `.info` uses - and stages the confirmation
    /// there via `pendingFinderDelete`, which `ProjectDetailView` picks up once it appears.
    private func handleDeleteAction(path: String) async {
        guard let project = await projectStore.project(withApproot: path) else {
            if let error = projectStore.error {
                presentError(error)
            }
            return
        }
        projectStore.pendingFinderDelete = project.id
        openWindow?(id: WindowID.projectDetail, value: project.id)
        NSApp.activateAfterOpeningWindow()
    }

    private func presentError(_ error: Error) {
        NSAlert(error: error).runModal()
    }
}
