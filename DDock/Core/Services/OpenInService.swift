import AppKit
import UniformTypeIdentifiers

enum OpenInServiceError: Error {
    case noDefaultEditor
    case editorNotFound(name: String)
    case terminalNotFound
}

extension OpenInServiceError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noDefaultEditor:
            "No default code editor is set. Choose one in Settings."
        case .editorNotFound(let name):
            "\(name) could not be found. It may have been moved or uninstalled."
        case .terminalNotFound:
            "No terminal application could be found."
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
    /// `.scratch/open-in-actions/research/terminal-detection.md`), then opens the project folder
    /// as a document with that app - no AppleScript, no `cd`, no Automation permission. Both
    /// Terminal.app (undocumented but long-established: the `open -a Terminal <path>` trick,
    /// confirmed empirically on this machine) and iTerm2 (documented: its `Info.plist` declares
    /// `CFBundleDocumentTypes` for `public.folder`, and its app delegate's `application:openFile:`
    /// sets a new session's working directory to a passed-in directory - confirmed from iTerm2's
    /// own source) treat a folder document the same way: a new window/session already `cd`'d
    /// into it. Any other detected terminal - or nothing registered - falls back to Terminal.app,
    /// the one DDock can always reach.
    static func openInTerminal(path: String) throws(OpenInServiceError) {
        let iTermBundleID = "com.googlecode.iterm2"
        let detectedURL = NSWorkspace.shared.urlForApplication(toOpen: .shellScript)
        let detectedBundleID = detectedURL.flatMap { Bundle(url: $0)?.bundleIdentifier }

        let terminalURL: URL
        if detectedBundleID == iTermBundleID, let detectedURL {
            terminalURL = detectedURL
        } else if let fallbackURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            terminalURL = fallbackURL
        } else {
            throw .terminalNotFound
        }

        NSWorkspace.shared.open(
            [URL(fileURLWithPath: path, isDirectory: true)],
            withApplicationAt: terminalURL,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }
}
