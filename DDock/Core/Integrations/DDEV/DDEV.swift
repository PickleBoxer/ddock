import Foundation

enum DDEVError: Error {
    case notInstalled
    case invalidOutput(underlying: any Error)
    /// ddev's own stderr, ANSI-stripped.
    case commandFailed(message: String)
}

extension DDEVError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .notInstalled:
            "DDEV could not be found. Install it via Homebrew or from ddev.com."
        case .invalidOutput(let underlying):
            "DDEV returned output DDock couldn't understand: \(underlying.localizedDescription)"
        case .commandFailed(let message):
            message
        }
    }
}

/// `ddev` invocations handed to the user's own terminal instead of run through `Shell` - `config`'s
/// wizard is interactive, `describe`'s fallback output is meant to be read directly, `tui` is a
/// full interactive dashboard, and the `utility`/`self-upgrade` commands just print diagnostic or
/// instructional text meant to be read.
enum DDEVTerminalCommand {
    static let config = "ddev config"
    static let describe = "ddev describe"
    static let tui = "ddev tui"
    static let selfUpgrade = "ddev self-upgrade"
    static let poweroff = "ddev poweroff"

    /// Neither takes a project-name argument - both operate on the current directory's project,
    /// like the `ProjectDiagnostic` commands below. `share` is interactive (streams a live tunnel
    /// URL until interrupted), `ssh` opens an interactive shell - both belong in the user's own
    /// terminal, not run through `Shell`.
    static let ssh = "ddev ssh"
    static let share = "ddev share"

    /// `ddev share --provider=<name>`, for the submenu's explicit ngrok/Cloudflared overrides -
    /// `share` above stays the bare, provider-less default, deferring to ddev's own precedence
    /// (per-project override, then global default, then ngrok).
    enum ShareProvider: String, CaseIterable, Sendable {
        case ngrok, cloudflared

        var displayName: String {
            switch self {
            case .ngrok: "ngrok"
            case .cloudflared: "Cloudflared"
            }
        }

        var menuTitle: String { "Share via \(displayName)" }

        var command: String { "ddev share --provider=\(rawValue)" }

        /// `ngrok` ships only as a Homebrew cask, not a formula - `cloudflared` is a regular
        /// formula. Confirmed live: `brew install ngrok` fails with no matching formula, while
        /// `brew install --cask ngrok` resolves correctly.
        var isHomebrewCask: Bool {
            switch self {
            case .ngrok: true
            case .cloudflared: false
            }
        }

        /// Neither ddev nor DDock has any config surface for these credentials - both are set up
        /// entirely through the provider's own CLI, outside both.
        var setupHint: String {
            switch self {
            case .ngrok: "Requires an ngrok.com account - run \"ngrok config add-authtoken <token>\" once in Terminal."
            case .cloudflared: "No login needed for a quick tunnel. For a custom domain, run \"cloudflared tunnel login\" first."
            }
        }

        static let setupDocsURL = URL(string: "https://docs.ddev.com/en/stable/users/topics/sharing/")!
    }

    /// Run with the project's `approot` as the working directory, so `ddev` picks it up as the
    /// current project without needing its name passed explicitly.
    enum ProjectDiagnostic {
        static let diagnose = "ddev utility diagnose"
        static let xdebugDiagnose = "ddev utility xdebug-diagnose"
        static let mutagenDiagnose = "ddev utility mutagen-diagnose"
        static let tlsDiagnose = "ddev utility tls-diagnose"
        static let composeConfig = "ddev utility compose-config"
    }

    /// Not tied to any one project - run from the user's home directory.
    static let portDiagnose = "ddev utility port-diagnose"
}

/// Execution and reachability detection for `ddev`, both against the one resolver each holder shares.
/// `DDEV`'s execution surface is split into role protocols in `DDEVRoles.swift` - `ProjectStore`,
/// `AddonStore`, and Settings each depend on the slice they call, not this concrete class, matching
/// the discipline `TerminalLauncher` already applies via `AppOpening`/`FileWriting`.
final class DDEV: ToolIntegration {
    private let pathResolver: ExecutablePathResolver

    init(pathResolver: ExecutablePathResolver) {
        self.pathResolver = pathResolver
    }

    static func live() -> DDEV {
        DDEV(pathResolver: ExecutablePathResolver(
            commonPaths: ExecutablePathResolver.standardHomebrewPaths(for: "ddev"),
            toolName: "ddev"
        ))
    }

    func status() async -> ToolStatus {
        await pathResolver.resolve() != nil ? .ready : .notInstalled
    }

    func fetchProjects() async throws(DDEVError) -> [DDEVProjectRecord] {
        let output = try await runDDEV(["list", "-j"], currentDirectoryURL: nil)
        do {
            return try JSONDecoder().decode(DDEVProjectRecordListResponse.self, from: Data(output.stdout.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    func describe(_ projectName: String) async throws(DDEVError) -> DDEVProjectRecord.DescribeFields {
        let output = try await runDDEV(["describe", projectName, "-j"], currentDirectoryURL: nil)
        do {
            return try JSONDecoder().decode(DDEVProjectRecordDescribeResponse.self, from: Data(output.stdout.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    /// Used to pick the version strategy (`DDEVVersionResolver`, ADR-0012) - not used for any
    /// user-visible display today.
    func version() async throws(DDEVError) -> DDEVVersion {
        let output = try await runDDEV(["version", "-j"], currentDirectoryURL: nil)
        do {
            return try JSONDecoder().decode(DDEVVersionResponse.self, from: Data(output.stdout.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    // MARK: - Lifecycle actions

    enum LifecycleCommand: String {
        case start, stop, restart
    }

    /// Mirrors `export-db`'s own compression flags; `.gzip` needs no flag at all since it's ddev's
    /// own default.
    enum ExportCompression: String, CaseIterable, Sendable {
        case gzip, bzip2, xz, none

        var arguments: [String] {
            switch self {
            case .gzip: []
            case .bzip2: ["--bzip2"]
            case .xz: ["--xz"]
            case .none: ["--gzip=false"]
            }
        }
    }

    func perform(_ command: LifecycleCommand, for projectName: String) async throws(DDEVError) {
        try await runLifecycleCommand(projectName, command.rawValue)
    }

    /// `ddev logs` has no JSON mode, so this is never decoded.
    func logs(_ projectName: String, service: String, tail: Int) async throws(DDEVError) -> String {
        let output = try await runDDEV(["logs", projectName, "-s", service, "--tail", String(tail)], currentDirectoryURL: nil)
        return output.stdout
    }

    /// Fire-and-forget - a missing `ddev`/failed handoff silently no-ops.
    func launchGUIClient(_ command: String, at approot: String) async {
        guard let path = await pathResolver.resolve() else { return }
        _ = try? await Shell.run(path, [command], currentDirectoryURL: URL(fileURLWithPath: approot, isDirectory: true))
    }

    private func runLifecycleCommand(_ projectName: String, _ command: String) async throws(DDEVError) {
        _ = try await runDDEV([command, projectName], currentDirectoryURL: nil)
    }

    // MARK: - Database management

    /// `--list -j` is the one snapshot command with a structured `raw` payload, keyed by project
    /// name; a project with no snapshots decodes that key to `nil` rather than an empty array.
    func listSnapshots(_ projectName: String) async throws(DDEVError) -> [DDEVSnapshot] {
        let output = try await runDDEV(["snapshot", projectName, "--list", "-j"], currentDirectoryURL: nil)
        do {
            let response = try JSONDecoder().decode(DDEVSnapshotListResponse.self, from: Data(output.stdout.utf8))
            return response.raw[projectName].flatMap { $0 } ?? []
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    /// No `--name` lets ddev auto-name the snapshot; a collision with an existing name is a
    /// graceful warning at exit 0, not a failure, so exit-code-decides is sufficient here.
    func createSnapshot(_ projectName: String, name: String?) async throws(DDEVError) {
        var arguments = ["snapshot", projectName]
        if let name { arguments += ["--name", name] }
        try await runCommand(arguments, currentDirectoryURL: nil)
    }

    /// `snapshot restore` takes no project-name argument at all - it always operates on the
    /// current-working-directory project, hence `approot` instead.
    func restoreSnapshot(name: String, approot: String) async throws(DDEVError) {
        try await runCommand(["snapshot", "restore", name], currentDirectoryURL: URL(fileURLWithPath: approot, isDirectory: true))
    }

    /// `--yes` skips ddev's own interactive confirmation - DDock's confirmation dialog already
    /// gated this before the call was ever made.
    func deleteSnapshot(_ projectName: String, name: String) async throws(DDEVError) {
        try await runCommand(["snapshot", projectName, "--cleanup", "--name", name, "--yes"], currentDirectoryURL: nil)
    }

    func exportDatabase(_ projectName: String, to destination: URL, compression: ExportCompression) async throws(DDEVError) {
        let arguments = ["export-db", projectName, "--file", destination.path] + compression.arguments
        try await runCommand(arguments, currentDirectoryURL: nil)
    }

    func importDatabase(_ projectName: String, from source: URL) async throws(DDEVError) {
        try await runCommand(["import-db", projectName, "--file", source.path], currentDirectoryURL: nil)
    }

    /// Takes no project-name argument, like `restore` - always the current-working-directory
    /// project, hence `approot`. `--target` is left at ddev's own default (the project's first
    /// configured upload dir), per this map's file-picker-UX decision.
    func importFiles(approot: String, from source: URL) async throws(DDEVError) {
        try await runCommand(["import-files", "--source", source.path], currentDirectoryURL: URL(fileURLWithPath: approot, isDirectory: true))
    }

    func checkDatabaseMatch(approot: String) async throws(DDEVError) -> String {
        try await runDiagnostic(["utility", "check-db-match"], approot: approot)
    }

    func volumeDatabaseVersion(approot: String) async throws(DDEVError) -> String {
        try await runDiagnostic(["utility", "get-volume-db-version"], approot: approot)
    }

    // MARK: - Xdebug / XHGui / project deletion

    /// `ddev xdebug` has an explicit `on`/`off` (unlike some ddev subcommands), so this drives it
    /// with the desired state directly - no blind `toggle`-then-refetch needed.
    func setXdebug(enabled: Bool, approot: String) async throws(DDEVError) {
        try await runCommand(["xdebug", enabled ? "on" : "off"], currentDirectoryURL: URL(fileURLWithPath: approot, isDirectory: true))
    }

    /// `describe`'s own `xdebug_enabled` field has been observed stale after toggling (DDEV
    /// v1.25.2) - `status`'s plain-text output is the only source confirmed to track real state.
    func xdebugStatus(approot: String) async throws(DDEVError) -> Bool {
        let text = try await runDiagnostic(["xdebug", "status"], approot: approot)
        return text.localizedCaseInsensitiveContains("enabled")
    }

    /// Only does anything when the project's effective `xhprof_mode` is `xhgui` - see
    /// `ProjectDetailRows.ProfilingToggleRow`'s doc comment. `xhprof_mode=prepend` uses the
    /// separate `setXhprof`/`xhprofStatus` pair below instead.
    func setXHGui(enabled: Bool, approot: String) async throws(DDEVError) {
        try await runCommand(["xhgui", enabled ? "on" : "off"], currentDirectoryURL: URL(fileURLWithPath: approot, isDirectory: true))
    }

    /// A dedicated live check, mirroring `xdebugStatus` - not sourced from `describe`'s
    /// `xhgui_status` field, so a row/menu item showing this doesn't need the heavier describe
    /// wave loaded at all.
    func xhguiStatus(approot: String) async throws(DDEVError) -> Bool {
        let text = try await runDiagnostic(["xhgui", "status"], approot: approot)
        return text.localizedCaseInsensitiveContains("enabled")
    }

    /// The `xhprof_mode=prepend` counterpart to `setXHGui`/`xhguiStatus` above - a genuinely
    /// separate DDEV feature, not another name for the same switch, despite both existing to serve
    /// the same underlying `xhprof` PECL extension.
    func setXhprof(enabled: Bool, approot: String) async throws(DDEVError) {
        try await runCommand(["xhprof", enabled ? "on" : "off"], currentDirectoryURL: URL(fileURLWithPath: approot, isDirectory: true))
    }

    func xhprofStatus(approot: String) async throws(DDEVError) -> Bool {
        let text = try await runDiagnostic(["xhprof", "status"], approot: approot)
        return text.localizedCaseInsensitiveContains("enabled")
    }

    /// `--yes` skips ddev's own interactive confirmation, matching `deleteSnapshot`'s convention -
    /// DDock's own confirmation dialog already gated this. No `--omit-snapshot`, so ddev keeps its
    /// default safety net of snapshotting the database first.
    func deleteProject(_ projectName: String) async throws(DDEVError) {
        try await runCommand(["delete", projectName, "--yes"], currentDirectoryURL: nil)
    }

    // MARK: - Add-ons

    func fetchAddonCatalog() async throws(DDEVError) -> [DDEVAddon] {
        let output = try await runDDEV(["add-on", "list", "-j"], currentDirectoryURL: nil)
        do {
            return try JSONDecoder().decode(DDEVAddonListResponse.self, from: Data(output.stdout.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    func fetchInstalledAddons(_ projectName: String) async throws(DDEVError) -> [DDEVInstalledAddon] {
        let output = try await runDDEV(["add-on", "list", "--installed", "--project", projectName, "-j"], currentDirectoryURL: nil)
        do {
            return try JSONDecoder().decode(DDEVAddonInstalledResponse.self, from: Data(output.stdout.utf8)).raw ?? []
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    /// `source` is either a catalog entry's `"user/repo"` or a bare URL/repo string typed into the
    /// "Install from URL" sheet - both take the identical `get` call. Re-running this on an
    /// already-installed add-on is the Update action; `get` performs no diffing (confirmed live),
    /// so every call pays the full install cost regardless of whether anything actually changed.
    func installAddon(_ source: String, for projectName: String) async throws(DDEVError) {
        try await runCommand(["add-on", "get", source, "--project", projectName], currentDirectoryURL: nil)
    }

    /// `name` is always `DDEVInstalledAddon.name`, confirmed to work as `remove`'s argument with
    /// zero translation.
    func removeAddon(_ name: String, for projectName: String) async throws(DDEVError) {
        try await runCommand(["add-on", "remove", name, "--project", projectName], currentDirectoryURL: nil)
    }

    // MARK: - Global configuration

    func fetchGlobalConfig() async throws(DDEVError) -> DDEVGlobalConfig {
        let output = try await runDDEV(["config", "global", "-j"], currentDirectoryURL: nil)
        do {
            return try JSONDecoder().decode(DDEVGlobalConfigResponse.self, from: Data(output.stdout.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    /// `flags` keys are bare `ddev config global` flag names (e.g. `"router-http-port"`), never
    /// prefixed with `--` by the caller - this is the one place that assembles the actual CLI
    /// arguments. Every changed field from a Draft Save lands in this single invocation (ADR-0013),
    /// never one call per field.
    func setGlobalConfig(_ flags: [String: String]) async throws(DDEVError) {
        guard !flags.isEmpty else { return }
        let args = flags.map { "--\($0.key)=\($0.value)" }
        try await runCommand(["config", "global"] + args, currentDirectoryURL: nil)
    }

    func resetPerformanceMode() async throws(DDEVError) {
        try await runCommand(["config", "global", "--performance-mode-reset"], currentDirectoryURL: nil)
    }

    /// Per-project counterpart to `setGlobalConfig` - confirmed live that this is a surgical
    /// single-invocation write to `.ddev/config.yaml` despite ddev's own "reconfiguring the
    /// project" banner. An empty scalar value clears a previously-set override back to inheriting
    /// the global default. `.list` values are joined into the single string `ddev config` expects
    /// for that flag via the current DDEV-version strategy (ADR-0012).
    func setProjectConfig(_ flags: [String: ProjectConfigFlagValue], approot: String) async throws(DDEVError) {
        guard !flags.isEmpty else { return }
        let strategy = await Self.currentVersionStrategy()
        let args = flags.map { name, value -> String in
            let stringValue = switch value {
            case .scalar(let string): string
            case .list(let values): strategy.joinedConfigValue(values)
            }
            return "--\(name)=\(stringValue)"
        }
        try await runCommand(["config"] + args, currentDirectoryURL: URL(fileURLWithPath: approot, isDirectory: true))
    }

    /// No ddev command exposes a project's file-sourced declared configuration as data - `describe
    /// -j` omits it, and `ddev config -j` performs a full reconfigure rather than a read. This is
    /// the narrow, deliberate exception to reading only through ddev's own commands (ADR-0010): a
    /// read-only parse of `.ddev/config.yaml`, purely for display - every write still goes through
    /// `setProjectConfig` above. Interpretation of the file's schema is delegated to the current
    /// DDEV-version strategy (ADR-0012). Never throws: a missing/unreadable file just means every
    /// field is unset.
    func fetchProjectConfigFileFields(approot: String) async -> DDEVProjectConfigFileFields {
        let configURL = URL(fileURLWithPath: approot, isDirectory: true).appending(path: ".ddev/config.yaml")
        guard let contents = try? String(contentsOf: configURL, encoding: .utf8) else {
            return DDEVProjectConfigFileFields()
        }
        return await Self.currentVersionStrategy().parseProjectConfigFile(contents)
    }

    private static func currentVersionStrategy() async -> any DDEVVersionStrategy {
        DDEVVersionStrategyResolver.strategy(for: await DDEVVersionResolver.shared.resolvedVersion())
    }

    // MARK: - Config value sourcing (ADR-0014)

    /// The valid-value set for `field`, read from the installed `ddev` binary's own hidden
    /// shell-completion introspection command (`ddev __complete config --<flag>=`) rather than
    /// mirrored from docs or a network source - falls back to `field.fallbackValues` if the call
    /// errors or returns something unparseable (missing `ddev`, or a future/past version that
    /// changed this flag's shape).
    func validConfigValues(for field: DDEVConfigField) async -> [String] {
        guard let path = await pathResolver.resolve() else { return field.fallbackValues }
        guard let output = try? await Shell.run(path, ["__complete", "config", "--\(field.rawValue)="]),
              output.exitCode == 0
        else { return field.fallbackValues }
        let values = Self.parseCompletionValues(output.stdout)
        return values.isEmpty ? field.fallbackValues : values
    }

    /// `ddev __complete` prints one valid value per line on stdout, followed by a `:<n>` shell
    /// directive line (its human-readable counterpart goes to stderr, confirmed live) - only that
    /// trailing line needs filtering out.
    private static func parseCompletionValues(_ stdout: String) -> [String] {
        stdout.split(separator: "\n").map(String.init).filter { !$0.hasPrefix(":") }
    }

    // MARK: - Maintenance

    func poweroff() async throws(DDEVError) {
        try await runCommand(["poweroff"], currentDirectoryURL: nil)
    }

    /// `--yes` skips ddev's own interactive confirmation, matching `deleteProject`'s convention -
    /// DDock's own confirmation dialog already gated this.
    func cleanAll() async throws(DDEVError) {
        try await runCommand(["clean", "--all", "--yes"], currentDirectoryURL: nil)
    }

    func deleteAllImages() async throws(DDEVError) {
        try await runCommand(["delete", "images", "--all", "--yes"], currentDirectoryURL: nil)
    }

    /// Shared shape for every `ddev` invocation: resolve the binary, run it, and turn a spawn
    /// failure or non-zero exit code into one `DDEVError` - what `fetchProjects`/`describe`/
    /// `logs`/`runLifecycleCommand`/`runCommand`/`runDiagnostic` all used to duplicate individually.
    private func runDDEV(_ arguments: [String], currentDirectoryURL: URL?) async throws(DDEVError) -> Shell.Output {
        guard let path = await pathResolver.resolve() else { throw .notInstalled }
        let output: Shell.Output
        do {
            output = try await Shell.run(path, arguments, currentDirectoryURL: currentDirectoryURL)
        } catch {
            throw .commandFailed(message: error.localizedDescription)
        }
        guard output.exitCode == 0 else {
            throw .commandFailed(message: Self.failureMessage(from: output))
        }
        return output
    }

    /// Shared shape for the fallible database/config commands: exit code decides success/failure,
    /// output is otherwise discarded.
    private func runCommand(_ arguments: [String], currentDirectoryURL: URL?) async throws(DDEVError) {
        _ = try await runDDEV(arguments, currentDirectoryURL: currentDirectoryURL)
    }

    /// `check-db-match`/`get-volume-db-version` have no useful JSON mode for a single plain
    /// sentence - run without `-j` and return the ANSI-stripped stdout text itself, matching
    /// `logs`'s plain-text convention.
    private func runDiagnostic(_ arguments: [String], approot: String) async throws(DDEVError) -> String {
        let output = try await runDDEV(arguments, currentDirectoryURL: URL(fileURLWithPath: approot, isDirectory: true))
        return Self.stripANSIEscapeCodes(output.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A pre-execution fatal error is a single JSON log line on stderr; prefer its `msg` when present.
    /// Family B commands (`export-db`/`import-db`/`import-files`) never produce that JSON line at
    /// all - their stderr is the one real error sentence followed by Cobra's own multi-paragraph
    /// `--help` usage dump, so that block is truncated off before returning the message.
    private static func failureMessage(from output: Shell.Output) -> String {
        if let fatalMessage = parseFatalLogMessage(output.stderr) {
            return fatalMessage
        }
        let stripped = stripANSIEscapeCodes(output.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        let message = truncatingUsageBlock(from: stripped)
        return message.isEmpty ? "ddev exited with status \(output.exitCode)." : message
    }

    private static func truncatingUsageBlock(from message: String) -> String {
        guard let range = message.range(of: "Usage:\n") else { return message }
        return message[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct FatalLogLine: Decodable {
        let msg: String
    }

    private static func parseFatalLogMessage(_ stderr: String) -> String? {
        let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(FatalLogLine.self, from: data).msg
    }

    /// Not a raw string literal (`#"..."#`) - inside one, `\u{1B}` is six literal characters, not
    /// the escape byte itself, so the pattern would never match a real ANSI sequence (confirmed
    /// live: this was silently a no-op until ticket 07's manual verification caught it surfacing
    /// unstripped codes in a `ddev config` failure alert).
    private static func stripANSIEscapeCodes(_ string: String) -> String {
        string.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
    }
}
