import Foundation

enum DDEVServiceError: Error {
    case notInstalled
    case invalidOutput(underlying: any Error)
    /// DDEV itself reported a failure (non-zero exit) - `message` is its own stderr text,
    /// ANSI-stripped. Distinct from `.invalidOutput`, which is scoped to JSON *decode* failures.
    case commandFailed(message: String)
}

extension DDEVServiceError: LocalizedError {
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

/// `final class`, not `struct`: stays consistent across every holder (injected via `Container`),
/// which value semantics would fork on copy. Execution-only - see `Toolchain` for whether `ddev`
/// itself is installed and reachable.
final class DDEVService {
    private let pathResolver: ExecutablePathResolver

    init(pathResolver: ExecutablePathResolver) {
        self.pathResolver = pathResolver
    }

    func fetchProjects() async throws(DDEVServiceError) -> [DDEVProject] {
        guard let path = await pathResolver.resolve() else {
            throw .notInstalled
        }
        let output = try await runJSON(path, ["list", "-j"])
        do {
            return try JSONDecoder().decode(DDEVListResponse.self, from: Data(output.stdout.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    func describe(_ projectName: String) async throws(DDEVServiceError) -> DDEVProjectDetail {
        guard let path = await pathResolver.resolve() else {
            throw .notInstalled
        }
        let output = try await runJSON(path, ["describe", projectName, "-j"])
        do {
            return try JSONDecoder().decode(DDEVDescribeResponse.self, from: Data(output.stdout.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    /// Shared by `fetchProjects()`/`describe(_:)`: checks the exit code *before* attempting to
    /// decode - a fatal error before `ddev` can even run the command (e.g. Docker unreachable)
    /// exits non-zero with empty stdout, which used to surface as an opaque "couldn't understand
    /// the output" `.invalidOutput` instead of ddev's own specific, already-descriptive message.
    private func runJSON(_ path: String, _ arguments: [String]) async throws(DDEVServiceError) -> Shell.Output {
        let output: Shell.Output
        do {
            output = try await Shell.run(path, arguments)
        } catch {
            throw .commandFailed(message: error.localizedDescription)
        }
        guard output.exitCode == 0 else {
            throw .commandFailed(message: Self.failureMessage(from: output))
        }
        return output
    }

    // MARK: - Lifecycle actions

    func start(_ projectName: String) async throws(DDEVServiceError) {
        try await runLifecycleCommand(projectName, "start")
    }

    func stop(_ projectName: String) async throws(DDEVServiceError) {
        try await runLifecycleCommand(projectName, "stop")
    }

    func restart(_ projectName: String) async throws(DDEVServiceError) {
        try await runLifecycleCommand(projectName, "restart")
    }

    /// One service's log tail, plain text - `ddev logs` has no JSON mode at all (unlike
    /// `list`/`describe`), so this is never decoded.
    func logs(_ projectName: String, service: String, tail: Int) async throws(DDEVServiceError) -> String {
        guard let path = await pathResolver.resolve() else { throw .notInstalled }
        let output: Shell.Output
        do {
            output = try await Shell.run(path, ["logs", projectName, "-s", service, "--tail", String(tail)])
        } catch {
            throw .commandFailed(message: error.localizedDescription)
        }
        guard output.exitCode == 0 else {
            throw .commandFailed(message: Self.failureMessage(from: output))
        }
        return output.stdout
    }

    /// Fire-and-forget handoff to a `ddev` GUI-database-client subcommand (`sequelace`,
    /// `tableplus`, etc., see `DatabaseClientLauncher`) - these scripts themselves hand off to
    /// `open` and return in well under a second, so nothing here waits on the launched app, and a
    /// missing `ddev`/failed handoff silently no-ops, matching this action's existing UX (no
    /// caller surfaces a failure for it today).
    func launchGUIClient(_ command: String, at approot: String) async {
        guard let path = await pathResolver.resolve() else { return }
        _ = try? await Shell.run(path, [command], currentDirectoryURL: URL(fileURLWithPath: approot, isDirectory: true))
    }

    /// `start`/`stop`/`restart` share this shape: no JSON requested at all (their `-j` output is
    /// an unstructured JSON-lines log stream, not worth parsing - see `docs/ddev.md`), success or
    /// failure decided purely by exit code. `Shell.run` is `@concurrent` - see its doc comment for
    /// why `start`/`restart`'s tens-of-seconds latency needs that, not just `nonisolated`.
    private func runLifecycleCommand(_ projectName: String, _ command: String) async throws(DDEVServiceError) {
        guard let path = await pathResolver.resolve() else { throw .notInstalled }
        let output: Shell.Output
        do {
            output = try await Shell.run(path, [command, projectName])
        } catch {
            throw .commandFailed(message: error.localizedDescription)
        }
        guard output.exitCode == 0 else {
            throw .commandFailed(message: Self.failureMessage(from: output))
        }
    }

    /// Fatal errors ddev hits before it can even run the command (Docker unreachable, etc.) are a
    /// single JSON log line on stderr - `{"level":"fatal","msg":"...","time":"..."}` - regardless
    /// of whether `-j` was passed. Prefer `msg` from that when present; it's already specific
    /// (e.g. "Docker error: failed to connect to the docker API at ...") - falls back to the raw,
    /// ANSI-stripped stderr text for commands whose failures aren't this structured (`start`/
    /// `stop`/`restart`/`logs` don't request `-j` at all - see their doc comment above).
    private static func failureMessage(from output: Shell.Output) -> String {
        if let fatalMessage = parseFatalLogMessage(output.stderr) {
            return fatalMessage
        }
        let message = stripANSIEscapeCodes(output.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? "ddev exited with status \(output.exitCode)." : message
    }

    private struct FatalLogLine: Decodable {
        let msg: String
    }

    private static func parseFatalLogMessage(_ stderr: String) -> String? {
        let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(FatalLogLine.self, from: data).msg
    }

    private static func stripANSIEscapeCodes(_ string: String) -> String {
        string.replacingOccurrences(of: #"\u{1B}\[[0-9;]*m"#, with: "", options: .regularExpression)
    }
}
