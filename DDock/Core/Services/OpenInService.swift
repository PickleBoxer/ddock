import AppKit
import UniformTypeIdentifiers

enum OpenInServiceError: Error {
    case noDefaultEditor
    case editorNotFound(name: String)
    case terminalScriptingFailed(message: String)
}

extension OpenInServiceError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noDefaultEditor:
            "No default code editor is set. Choose one in Settings."
        case .editorNotFound(let name):
            "\(name) could not be found. It may have been moved or uninstalled."
        case .terminalScriptingFailed(let message):
            "Couldn't open Terminal: \(message)"
        }
    }
}

/// Cross-cutting: launches external apps against a project's `approot`. Used by both
/// `ProjectDetailView` and `ListView`, not just `SettingsView` where the editor is chosen - see
/// `docs/open-in.md`.
enum OpenInService {
    struct CodeEditor: Identifiable, Sendable, Hashable {
        let bundleIdentifier: String
        let name: String
        var id: String { bundleIdentifier }
    }

    /// Bundle identifiers researched against each vendor's own docs/repo, not guessed - see
    /// `.scratch/open-in-actions/research/editor-bundle-ids.md`. Cursor's is a frozen artifact of
    /// a discontinued third-party build tool (ToDesktop) - the single highest-risk entry here if
    /// Cursor changes build tooling again.
    static let knownEditors: [CodeEditor] = [
        CodeEditor(bundleIdentifier: "com.microsoft.VSCode", name: "Visual Studio Code"),
        CodeEditor(bundleIdentifier: "com.microsoft.VSCodeInsiders", name: "Visual Studio Code Insiders"),
        CodeEditor(bundleIdentifier: "com.todesktop.230313mzl4w4u92", name: "Cursor"),
        CodeEditor(bundleIdentifier: "com.sublimetext.4", name: "Sublime Text"),
        CodeEditor(bundleIdentifier: "dev.zed.Zed", name: "Zed"),
        CodeEditor(bundleIdentifier: "dev.zed.Zed-Preview", name: "Zed Preview"),
        CodeEditor(bundleIdentifier: "dev.zed.Zed-Nightly", name: "Zed Nightly"),
        CodeEditor(bundleIdentifier: "com.apple.dt.Xcode", name: "Xcode"),
        CodeEditor(bundleIdentifier: "com.barebones.bbedit", name: "BBEdit"),
        CodeEditor(bundleIdentifier: "com.macromates.TextMate", name: "TextMate"),
        CodeEditor(bundleIdentifier: "com.panic.Nova", name: "Nova")
    ]

    static var installedEditors: [CodeEditor] {
        knownEditors.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleIdentifier) != nil }
    }

    private static let selectedEditorDefaultsKey = "OpenInService.selectedEditorBundleID"

    /// One source of truth for the persisted preference - `SettingsView`'s `Picker` binds here
    /// directly rather than each reader declaring its own `@AppStorage`.
    static var selectedEditorBundleID: String? {
        get { UserDefaults.standard.string(forKey: selectedEditorDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: selectedEditorDefaultsKey) }
    }

    static func openInEditor(path: String) throws(OpenInServiceError) {
        guard let bundleID = selectedEditorBundleID else { throw .noDefaultEditor }
        guard let editorURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            let name = knownEditors.first { $0.bundleIdentifier == bundleID }?.name ?? "The selected editor"
            throw .editorNotFound(name: name)
        }
        NSWorkspace.shared.open(
            [URL(fileURLWithPath: path)],
            withApplicationAt: editorURL,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }

    /// Opens the project folder itself, showing its contents - not
    /// `activateFileViewerSelecting(_:)`, which reveals it *selected inside its parent* (Finder's
    /// "Reveal in Finder" semantics), one level too high for this action.
    static func openInFinder(path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
    }

    /// Detects the user's default terminal via LaunchServices' shell-script handler (see
    /// `.scratch/open-in-actions/research/terminal-detection.md`). Terminal.app and iTerm2 are
    /// handled precisely; any other detected terminal - or nothing registered - falls back to
    /// Terminal.app, the one DDock can always reach.
    static func openInTerminal(path: String) throws(OpenInServiceError) {
        let iTermBundleID = "com.googlecode.iterm2"
        let detectedBundleID = NSWorkspace.shared.urlForApplication(toOpen: .shellScript)
            .flatMap { Bundle(url: $0)?.bundleIdentifier }

        guard detectedBundleID == iTermBundleID else {
            try openInTerminalApp(path: path)
            return
        }
        try openInITerm(path: path)
    }

    /// Terminal.app treats a folder passed as a "document" specially: opening it launches a new
    /// window already `cd`'d into that folder - no AppleScript, no Automation permission, no
    /// cold-launch double-window bug. Undocumented by Apple, but long-established (the
    /// `open -a Terminal <path>` trick) and confirmed empirically (osascript/`open`, this
    /// machine, both cold-launched and already-running). No equivalent confirmed contract exists
    /// for other terminals, which is why this path is Terminal.app-only.
    private static func openInTerminalApp(path: String) throws(OpenInServiceError) {
        guard let terminalURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            throw .terminalScriptingFailed(message: "Terminal.app could not be found.")
        }
        NSWorkspace.shared.open(
            [URL(fileURLWithPath: path, isDirectory: true)],
            withApplicationAt: terminalURL,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }

    /// iTerm2 has no confirmed folder-opening contract, so it stays on its documented AppleScript
    /// scripting dictionary. A cold-launched iTerm2 already has its own default startup window by
    /// the time a window-creating command runs - asking it to create *another* window on top of
    /// that gives two (confirmed for Terminal.app's equivalent bug; mirrored here, not
    /// independently verified since iTerm2 isn't installed on this machine). Only when iTerm2 was
    /// already running does `create window` give exactly the one new window wanted; when it
    /// wasn't, this targets the window the launch already created instead of asking for another.
    private static func openInITerm(path: String) throws(OpenInServiceError) {
        let iTermBundleID = "com.googlecode.iterm2"
        let wasAlreadyRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: iTermBundleID).isEmpty
        let command = "\"cd \" & quoted form of \(appleScriptStringLiteral(path)) & \" && exec $SHELL -l\""
        let script = wasAlreadyRunning
            ? """
              tell application "iTerm2"
                  create window with default profile command \(command)
                  activate
              end tell
              """
            : """
              tell application "iTerm2"
                  activate
                  tell current window to tell current session to write text \(command)
              end tell
              """

        guard let appleScript = NSAppleScript(source: script) else {
            throw .terminalScriptingFailed(message: "Couldn't compile the launch script.")
        }
        var errorInfo: NSDictionary?
        appleScript.executeAndReturnError(&errorInfo)
        if let message = errorInfo?[NSAppleScript.errorMessage] as? String {
            throw .terminalScriptingFailed(message: message)
        }
    }

    /// Escapes a path for embedding as an AppleScript string literal - not shell escaping.
    /// `quoted form of` in the script above does the actual shell-quoting at runtime.
    private static func appleScriptStringLiteral(_ string: String) -> String {
        let escaped = string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
