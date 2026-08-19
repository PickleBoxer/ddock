import AppKit
import UniformTypeIdentifiers

/// Launches a project's `approot` in the user's chosen terminal, optionally running a command.
enum TerminalLauncher {
    /// Terminals confirmed to open a folder document already `cd`'d into it - owns each one's
    /// bundle ID and display name, so `apps.knownApps` and the launch-strategy `switch` in
    /// `open(runningCommand:at:)` can't drift apart the way two independently-hand-kept lists did.
    enum KnownTerminal: CaseIterable {
        case appleTerminal
        case iTerm
        case ghostty
        case warp

        var bundleIdentifier: String {
            switch self {
            case .appleTerminal: "com.apple.Terminal"
            case .iTerm: "com.googlecode.iterm2"
            case .ghostty: "com.mitchellh.ghostty"
            case .warp: "dev.warp.Warp-Stable"
            }
        }

        var name: String {
            switch self {
            case .appleTerminal: "Terminal"
            case .iTerm: "iTerm2"
            case .ghostty: "Ghostty"
            case .warp: "Warp"
            }
        }

        init?(bundleIdentifier: String?) {
            guard let bundleIdentifier, let match = Self.allCases.first(where: { $0.bundleIdentifier == bundleIdentifier })
            else { return nil }
            self = match
        }
    }

    static let apps = SelectableExternalApp(
        knownApps: KnownTerminal.allCases.map { KnownApp(bundleIdentifier: $0.bundleIdentifier, name: $0.name) },
        // Key kept as `OpenInService.*` - renaming the type shouldn't reset a user's saved choice.
        defaultsKey: "OpenInService.selectedTerminalBundleID"
    )

    static var installedTerminals: [KnownApp] { apps.installedApps }

    /// `nil` means auto-detect the OS default, not unset.
    static var selectedTerminalBundleID: String? {
        get { apps.selectedBundleID }
        set { apps.selectedBundleID = newValue }
    }

    static func open(path: String, appOpener: AppOpening = LiveAppOpener()) async throws(LaunchError) {
        let terminalURL = try resolveTerminalURL()
        do {
            try await appOpener.open(
                [URL(fileURLWithPath: path, isDirectory: true)],
                withApplicationAt: terminalURL,
                configuration: NSWorkspace.OpenConfiguration()
            )
        } catch {
            throw .terminalLaunchFailed(underlying: error)
        }
    }

    /// Unlike `open(path:)`, also runs `command`. No AppleScript/Automation permission needed.
    /// `fileWriter`/`appOpener` are a seam around the disk writes and app hand-offs below, kept
    /// independent of the URL-building/quoting logic that constructs their content.
    static func open(
        runningCommand command: String, at path: String,
        fileWriter: FileWriting = LiveFileWriter(), appOpener: AppOpening = LiveAppOpener()
    ) async throws(LaunchError) {
        let terminalURL = try resolveTerminalURL()
        switch KnownTerminal(bundleIdentifier: Bundle(url: terminalURL)?.bundleIdentifier) {
        case .warp:
            try await openInWarp(
                runningCommand: command, at: path, fileWriter: fileWriter, appOpener: appOpener)
        case .iTerm:
            try await openInITerm(runningCommand: command, at: path, appOpener: appOpener)
        case .ghostty:
            try openInGhostty(runningCommand: command, at: path, ghosttyURL: terminalURL)
        case .appleTerminal, nil:
            // Terminal.app has no CLI/URL-scheme hook; a temp script is the only permission-free
            // option. Also the fallback for any custom/unrecognized terminal the user picked via
            // `chooseCustomApp()`.
            try await openInTerminalAppWithScript(
                runningCommand: command, at: path, terminalURL: terminalURL, fileWriter: fileWriter,
                appOpener: appOpener
            )
        }
    }

    // TODO: Maybe do not open in terminal but as shell script in the background
    private static func openInTerminalAppWithScript(
        runningCommand command: String, at path: String, terminalURL: URL,
        fileWriter: FileWriting, appOpener: AppOpening
    ) async throws(LaunchError) {
        // Self-deleting: `rm` on an open file unlinks it without disturbing the running shell.
        let script = "#!\(Shell.userShellPath)\nrm -- \"$0\"\ncd \(shellQuoted(path))\n\(command)\nexec \(Shell.userShellPath)\n"
        let scriptURL = URL(fileURLWithPath: path, isDirectory: true)
            .appending(path: ".ddock-\(UUID().uuidString).command")
        try writeExecutable(script, to: scriptURL, fileWriter: fileWriter)

        do {
            try await appOpener.open(
                [scriptURL],
                withApplicationAt: terminalURL,
                configuration: NSWorkspace.OpenConfiguration()
            )
        } catch {
            throw .terminalLaunchFailed(underlying: error)
        }
    }

    /// iTerm2's URL scheme prompts for confirmation before running.
    private static func openInITerm(
        runningCommand command: String, at path: String, appOpener: AppOpening
    ) async throws(LaunchError) {
        var components = URLComponents(string: "iterm2://command")!
        components.queryItems = [
            URLQueryItem(name: "c", value: command),
            URLQueryItem(name: "d", value: path),
        ]
        guard let url = components.url else { return }
        do {
            try await appOpener.open(url)
        } catch {
            throw .terminalLaunchFailed(underlying: error)
        }
    }

    /// Ghostty's `-e <command>` CLI shortcut only works running the `ghostty` binary directly - on
    /// macOS, `open -na Ghostty.app --args` only recognizes `--key=value` config overrides, so
    /// `-e` there is silently ignored. `--initial-command=<program> <args>` is the form that works
    /// through `open --args`. `-l`: without a login shell, PATH additions (e.g. Homebrew) are
    /// missing. `-n` targets a new instance, since `initial-command` only applies to the first
    /// surface of a freshly launched instance.
    private static func openInGhostty(
        runningCommand command: String, at path: String, ghosttyURL: URL
    ) throws(LaunchError) {
        do {
            try Shell.launch(
                "/usr/bin/open",
                [
                    "-na", ghosttyURL.path, "--args",
                    "--initial-command=\(Shell.userShellPath) -l -c \"cd \(shellQuoted(path)) && \(command); exec \(Shell.userShellPath) -l\"",
                ])
        } catch {
            throw .terminalLaunchFailed(underlying: error)
        }
    }

    /// Warp Launch Configs live in `~/.warp/launch_configurations/`, opened via `warp://launch/<name>`.
    private static func openInWarp(
        runningCommand command: String, at path: String, fileWriter: FileWriting,
        appOpener: AppOpening
    ) async throws(LaunchError) {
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
        let configsDirectory = FileManager.default.homeDirectoryForCurrentUser.appending(
            path: ".warp/launch_configurations")
        let configURL = configsDirectory.appending(path: "\(name).yaml")
        do {
            try fileWriter.createDirectory(at: configsDirectory)
            try fileWriter.write(yaml, to: configURL)
        } catch {
            throw .scriptWriteFailed(underlying: error)
        }

        guard let launchURL = URL(string: "warp://launch/\(name)") else { return }
        do {
            try await appOpener.open(launchURL)
        } catch {
            throw .terminalLaunchFailed(underlying: error)
        }
    }

    private static func writeExecutable(_ script: String, to url: URL, fileWriter: FileWriting)
        throws(LaunchError)
    {
        do {
            try fileWriter.write(script, to: url)
            try fileWriter.setPosixPermissions(0o755, ofItemAt: url)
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
        let escaped =
            path
            .replacing("\\", with: "\\\\")
            .replacing("\"", with: "\\\"")
            .replacing("\n", with: "\\n")
        return "\"\(escaped)\""
    }

    private static func resolveTerminalURL() throws(LaunchError) -> URL {
        if let bundleID = selectedTerminalBundleID {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            else {
                let name = apps.name(forBundleID: bundleID) ?? "The selected terminal"
                throw .selectedTerminalNotFound(name: name)
            }
            return url
        }

        // Falls back to Terminal.app unless LaunchServices' default is itself a known terminal.
        if let detectedURL = NSWorkspace.shared.urlForApplication(toOpen: .shellScript),
            let detectedBundleID = Bundle(url: detectedURL)?.bundleIdentifier,
            apps.isKnown(bundleIdentifier: detectedBundleID)
        {
            return detectedURL
        }
        guard
            let fallbackURL = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: KnownTerminal.appleTerminal.bundleIdentifier)
        else {
            throw .terminalNotFound
        }
        return fallbackURL
    }
}
