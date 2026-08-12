import AppKit

/// Opens a project's `approot` in Finder, or a URL in the default browser - both stateless, unlike
/// `EditorLauncher`/`TerminalLauncher`, which carry a user-chosen app preference and can fail.
enum WorkspaceLauncher {
    /// Shows the folder's contents, not `activateFileViewerSelecting(_:)`, which reveals it one level up.
    static func openInFinder(path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
    }

    /// Silent no-op on an unparseable URL - callers only offer this when `primaryURL` is present.
    static func openInBrowser(urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }
}
