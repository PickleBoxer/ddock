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

/// Launches external apps (editor, terminal, Finder, browser) against a project's `approot`.
enum OpenInService {
    /// A third-party app identified by bundle identifier.
    struct KnownApp: Identifiable, Sendable, Hashable {
        let bundleIdentifier: String
        let name: String
        var id: String { bundleIdentifier }
    }

    /// Cursor's bundle ID is tied to a discontinued build tool (ToDesktop) and may change.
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

    /// Only terminals confirmed to open a folder document already `cd`'d into it.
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

    static var selectedEditorBundleID: String? {
        get { UserDefaults.standard.string(forKey: selectedEditorDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: selectedEditorDefaultsKey) }
    }

    /// `nil` means auto-detect the OS default, not unset.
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

    /// Shows the folder's contents, not `activateFileViewerSelecting(_:)`, which reveals it one level up.
    static func openInFinder(path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
    }

    /// Silent no-op on an unparseable URL - callers only offer this when `primaryURL` is present.
    static func openInBrowser(urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    static func openInTerminal(path: String) throws(OpenInServiceError) {
        let terminalURL = try resolveTerminalURL()
        NSWorkspace.shared.open(
            [URL(fileURLWithPath: path, isDirectory: true)],
            withApplicationAt: terminalURL,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }

    /// Unlike `openInTerminal(path:)`, also runs `command`. No AppleScript/Automation permission needed.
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
            // Terminal.app has no CLI/URL-scheme hook; a temp script is the only permission-free option.
            try openInTerminalAppWithScript(runningCommand: command, at: path, terminalURL: terminalURL)
        }
    }

    private static func openInTerminalAppWithScript(
        runningCommand command: String, at path: String, terminalURL: URL
    ) throws(OpenInServiceError) {
        // Self-deleting: `rm` on an open file unlinks it without disturbing the running shell.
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

    /// iTerm2's URL scheme prompts for confirmation before running.
    private static func openInITerm(runningCommand command: String, at path: String) {
        var components = URLComponents(string: "iterm2://command")!
        components.queryItems = [
            URLQueryItem(name: "c", value: command),
            URLQueryItem(name: "d", value: path)
        ]
        guard let url = components.url else { return }
        NSWorkspace.shared.open(url)
    }

    /// Ghostty's `-e` needs `open -na` to target a new instance.
    private static func openInGhostty(
        runningCommand command: String, at path: String, ghosttyURL: URL
    ) throws(OpenInServiceError) {
        // -l: without a login shell, PATH additions (e.g. Homebrew) are missing.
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

    /// Warp Launch Configs live in `~/.warp/launch_configurations/`, opened via `warp://launch/<name>`.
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

    /// Single-quotes to block `$(...)` shell injection.
    private static func shellQuoted(_ path: String) -> String {
        "'\(path.replacing("'", with: "'\\''"))'"
    }

    /// Escapes for YAML to block key injection.
    private static func yamlQuoted(_ path: String) -> String {
        let escaped = path
            .replacing("\\", with: "\\\\")
            .replacing("\"", with: "\\\"")
            .replacing("\n", with: "\\n")
        return "\"\(escaped)\""
    }

    private static func resolveTerminalURL() throws(OpenInServiceError) -> URL {
        if let bundleID = selectedTerminalBundleID {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                let name = knownTerminals.first { $0.bundleIdentifier == bundleID }?.name ?? "The selected terminal"
                throw .selectedTerminalNotFound(name: name)
            }
            return url
        }

        // Falls back to Terminal.app unless LaunchServices' default is itself a known terminal.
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
