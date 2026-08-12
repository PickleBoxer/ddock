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
        guard url.scheme == "ddock", url.host == "finder-action",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems,
              let type = queryItems.first(where: { $0.name == "type" })?.value,
              let path = queryItems.first(where: { $0.name == "path" })?.value
        else { return }

        switch type {
        case "config":
            do {
                try TerminalLauncher.open(runningCommand: DDEVTerminalCommand.config, at: path)
            } catch {
                presentError(error)
            }
        case "info":
            Task { await handleInfoAction(path: path) }
        default:
            break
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
                try TerminalLauncher.open(runningCommand: DDEVTerminalCommand.describe, at: path)
            }
        } catch {
            presentError(error)
        }
    }

    private func presentError(_ error: Error) {
        NSAlert(error: error).runModal()
    }
}
