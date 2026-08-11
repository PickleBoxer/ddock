import AppKit
import UniformTypeIdentifiers

enum OpenInServiceError: Error {
    case noDefaultEditor
    case editorNotFound(name: String)
    case selectedTerminalNotFound(name: String)
    case terminalNotFound
    case scriptWriteFailed(underlying: Error)
    case terminalLaunchFailed(underlying: Error)
}

extension OpenInServiceError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noDefaultEditor:
            "No default code editor is set. Choose one in Settings."
        case .editorNotFound(let name):
            "\(name) could not be found. It may have been moved or uninstalled."
        case .selectedTerminalNotFound(let name):
            "\(name) could not be found. It may have been moved or uninstalled."
        case .terminalNotFound:
            "No terminal application could be found."
        case .scriptWriteFailed(let underlying):
            "Couldn't prepare the terminal command: \(underlying.localizedDescription)"
        case .terminalLaunchFailed(let underlying):
            "Couldn't launch the terminal: \(underlying.localizedDescription)"
        }
    }
}

/// Cross-cutting: launches external apps against a project's `approot`. Used by both
/// `ProjectDetailView` and `ListView`, not just `SettingsView` where the editor/terminal are
/// chosen - see `docs/open-in.md`.
enum OpenInService {
    /// A known third-party app, identified by bundle identifier - shared shape for both the
    /// editor and terminal candidate lists below.
    struct KnownApp: Identifiable, Sendable, Hashable {
        let bundleIdentifier: String
        let name: String
        var id: String { bundleIdentifier }
    }

    /// Bundle identifiers researched against each vendor's own docs/repo, not guessed - see
    /// `.scratch/open-in-actions/research/editor-bundle-ids.md`. Cursor's is a frozen artifact of
    /// a discontinued third-party build tool (ToDesktop) - the single highest-risk entry here if
    /// Cursor changes build tooling again.
    static let knownEditors: [KnownApp] = [
        KnownApp(bundleIdentifier: "com.microsoft.VSCode", name: "Visual Studio Code"),
        KnownApp(bundleIdentifier: "com.microsoft.VSCodeInsiders", name: "Visual Studio Code Insiders"),
        KnownApp(bundleIdentifier: "com.todesktop.230313mzl4w4u92", name: "Cursor"),
        KnownApp(bundleIdentifier: "com.sublimetext.4", name: "Sublime Text"),
        KnownApp(bundleIdentifier: "dev.zed.Zed", name: "Zed"),
        KnownApp(bundleIdentifier: "dev.zed.Zed-Preview", name: "Zed Preview"),
        KnownApp(bundleIdentifier: "dev.zed.Zed-Nightly", name: "Zed Nightly"),
        KnownApp(bundleIdentifier: "com.apple.dt.Xcode", name: "Xcode"),
        KnownApp(bundleIdentifier: "com.barebones.bbedit", name: "BBEdit"),
        KnownApp(bundleIdentifier: "com.macromates.TextMate", name: "TextMate"),
        KnownApp(bundleIdentifier: "com.panic.Nova", name: "Nova")
    ]

    static var installedEditors: [KnownApp] {
        knownEditors.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleIdentifier) != nil }
    }

    /// Only terminals confirmed (or, for closed-source Warp, strongly evidenced from its own
    /// docs) to honor a folder passed as a document by opening a new window/session `cd`'d into
    /// it - see `docs/open-in.md`. Alacritty and WezTerm are deliberately excluded: neither
    /// supports this mechanism at all (confirmed from their own source).
    static let knownTerminals: [KnownApp] = [
        KnownApp(bundleIdentifier: "com.apple.Terminal", name: "Terminal"),
        KnownApp(bundleIdentifier: "com.googlecode.iterm2", name: "iTerm2"),
        KnownApp(bundleIdentifier: "com.mitchellh.ghostty", name: "Ghostty"),
        KnownApp(bundleIdentifier: "dev.warp.Warp-Stable", name: "Warp")
    ]

    static var installedTerminals: [KnownApp] {
        knownTerminals.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleIdentifier) != nil }
    }

    private static let selectedEditorDefaultsKey = "OpenInService.selectedEditorBundleID"
    private static let selectedTerminalDefaultsKey = "OpenInService.selectedTerminalBundleID"

    /// One source of truth for the persisted preference - `SettingsView`'s `Picker` binds here
    /// directly rather than each reader declaring its own `@AppStorage`.
    static var selectedEditorBundleID: String? {
        get { UserDefaults.standard.string(forKey: selectedEditorDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: selectedEditorDefaultsKey) }
    }

    /// `nil` means "no explicit choice" - `openInTerminal(path:)` falls back to auto-detecting
    /// the OS default. Unlike the editor (where `nil` just means unset/broken), `nil` here is a
    /// meaningful, intentional state, not just an absence.
    static var selectedTerminalBundleID: String? {
        get { UserDefaults.standard.string(forKey: selectedTerminalDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: selectedTerminalDefaultsKey) }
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

    /// Opens a project's primary URL directly, never shelling out to `ddev launch` itself - that
    /// command only works from inside the project directory and, per
    /// `.scratch/ddev-lifecycle-actions/research/command-catalog-gap-analysis.md`, its own
    /// no-argument default behavior is just opening this same URL, which DDock already has
    /// decoded. No error case: an unparseable/missing URL is a silent no-op, since callers are
    /// expected to only offer this action when `primaryURL` is present (see `docs/open-in.md`).
    static func openInBrowser(urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Opens the project folder as a document with the resolved terminal - no AppleScript, no
    /// `cd`, no Automation permission. `knownTerminals` are all confirmed (or, for closed-source
    /// Warp, strongly evidenced) to honor a folder document by opening a new window/session
    /// already `cd`'d into it - see `docs/open-in.md`.
    static func openInTerminal(path: String) throws(OpenInServiceError) {
        let terminalURL = try resolveTerminalURL()
        NSWorkspace.shared.open(
            [URL(fileURLWithPath: path, isDirectory: true)],
            withApplicationAt: terminalURL,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }

    /// Opens a terminal already running `command` inside `path` - unlike `openInTerminal(path:)`,
    /// which only `cd`s. No AppleScript, no Automation permission anywhere; each terminal gets
    /// whatever permission-free mechanism it actually supports, since none share one.
    static func openInTerminal(runningCommand command: String, at path: String) throws(OpenInServiceError) {
        let terminalURL = try resolveTerminalURL()
        switch Bundle(url: terminalURL)?.bundleIdentifier {
        case "dev.warp.Warp-Stable":
            try openInWarp(runningCommand: command, at: path)
        case "com.googlecode.iterm2":
            openInITerm(runningCommand: command, at: path)
        case "com.mitchellh.ghostty":
            try openInGhostty(runningCommand: command, at: path, ghosttyURL: terminalURL)
        default:
            // Terminal.app: no CLI flag or URL scheme exists for this (confirmed - Cocoa apps
            // ignore launch arguments, and `do script` requires AppleScript) - the temp script
            // stays the only permission-free option here.
            try openInTerminalAppWithScript(runningCommand: command, at: path, terminalURL: terminalURL)
        }
    }

    private static func openInTerminalAppWithScript(
        runningCommand command: String, at path: String, terminalURL: URL
    ) throws(OpenInServiceError) {
        // Self-deleting: rm on an open/executing file only removes the directory entry, not the
        // underlying data until the shell (which already opened it) closes it - leaves nothing
        // behind in the project folder.
        let script = "#!/bin/zsh\nrm -- \"$0\"\ncd \(shellQuoted(path))\n\(command)\nexec $SHELL\n"
        let scriptURL = URL(fileURLWithPath: path, isDirectory: true)
            .appending(path: ".ddock-\(UUID().uuidString).command")
        try writeExecutable(script, to: scriptURL)

        NSWorkspace.shared.open(
            [scriptURL],
            withApplicationAt: terminalURL,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }

    /// iTerm2's own URL scheme opens a "Run Command from URL" dialog with a Run button - no temp
    /// file, no AppleScript, and the click is an explicit confirmation rather than an auto-run.
    private static func openInITerm(runningCommand command: String, at path: String) {
        var components = URLComponents(string: "iterm2://command")!
        components.queryItems = [
            URLQueryItem(name: "c", value: command),
            URLQueryItem(name: "d", value: path)
        ]
        guard let url = components.url else { return }
        NSWorkspace.shared.open(url)
    }

    /// Ghostty's `-e <command>` flag runs a command directly, but only via `open -na` (a new
    /// instance) - confirmed against Ghostty's own docs. `Process` is safe here: this runs in
    /// DDock's unsandboxed main process, not the extension.
    private static func openInGhostty(
        runningCommand command: String, at path: String, ghosttyURL: URL
    ) throws(OpenInServiceError) {
        // -l (login shell): `-e` skips the normal login-shell startup, so without it `.zprofile`
        // never runs and PATH additions (e.g. Homebrew's) are missing - `ddev` wouldn't resolve.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = [
            "-na", ghosttyURL.path, "--args", "-e", "/bin/zsh", "-l", "-c",
            "cd \(shellQuoted(path)) && \(command); exec /bin/zsh -l"
        ]
        do {
            try process.run()
        } catch {
            throw .terminalLaunchFailed(underlying: error)
        }
    }

    /// Warp Launch Configurations live in `~/.warp/launch_configurations/` and are opened via
    /// `warp://launch/<name>` - `cwd` must be an absolute path, which `path` already is.
    private static func openInWarp(runningCommand command: String, at path: String) throws(OpenInServiceError) {
        let name = "ddock-\(UUID().uuidString)"
        let yaml = """
        name: \(name)
        windows:
          - tabs:
              - layout:
                  cwd: \(yamlQuoted(path))
                  commands:
                    - exec: \(command)

        """
        let configsDirectory = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".warp/launch_configurations")
        let configURL = configsDirectory.appending(path: "\(name).yaml")
        do {
            try FileManager.default.createDirectory(at: configsDirectory, withIntermediateDirectories: true)
            try yaml.write(to: configURL, atomically: true, encoding: .utf8)
        } catch {
            throw .scriptWriteFailed(underlying: error)
        }

        guard let launchURL = URL(string: "warp://launch/\(name)") else { return }
        NSWorkspace.shared.open(launchURL)
    }

    private static func writeExecutable(_ script: String, to url: URL) throws(OpenInServiceError) {
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        } catch {
            throw .scriptWriteFailed(underlying: error)
        }
    }

    /// POSIX single-quotes a path for a shell script - unlike double quotes, this suppresses
    /// `$(...)` expansion, a command-injection risk since `path` is arbitrary.
    private static func shellQuoted(_ path: String) -> String {
        "'\(path.replacing("'", with: "'\\''"))'"
    }

    /// Double-quotes a path as a YAML scalar - unescaped, a crafted path could inject extra YAML
    /// keys into the Launch Configuration.
    private static func yamlQuoted(_ path: String) -> String {
        let escaped = path
            .replacing("\\", with: "\\\\")
            .replacing("\"", with: "\\\"")
            .replacing("\n", with: "\\n")
        return "\"\(escaped)\""
    }

    private static func resolveTerminalURL() throws(OpenInServiceError) -> URL {
        // An explicit choice always wins over auto-detection, same precedence as the editor.
        if let bundleID = selectedTerminalBundleID {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                let name = knownTerminals.first { $0.bundleIdentifier == bundleID }?.name ?? "The selected terminal"
                throw .selectedTerminalNotFound(name: name)
            }
            return url
        }

        // No explicit choice: trust LaunchServices' shell-script default handler (see
        // `.scratch/open-in-actions/research/terminal-detection.md`) only when it points at a
        // terminal DDock knows supports the folder-document trick - anything else falls back to
        // Terminal.app, the one DDock can always reach.
        if let detectedURL = NSWorkspace.shared.urlForApplication(toOpen: .shellScript),
           let detectedBundleID = Bundle(url: detectedURL)?.bundleIdentifier,
           knownTerminals.contains(where: { $0.bundleIdentifier == detectedBundleID }) {
            return detectedURL
        }
        guard let fallbackURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            throw .terminalNotFound
        }
        return fallbackURL
    }
}
