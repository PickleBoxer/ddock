import Foundation

enum DDEVServiceError: Error {
    case notInstalled
    case invalidOutput(underlying: any Error)
    /// ddev's own stderr, ANSI-stripped.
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

/// `ddev` invocations handed to the user's own terminal instead of run through `Shell` - `config`'s
/// wizard is interactive, and `describe`'s fallback output is meant to be read directly.
enum DDEVTerminalCommand {
    static let config = "ddev config"
    static let describe = "ddev describe"
}

/// Execution-only - see `Toolchain` for install/reachability detection.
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

    /// Checks the exit code before decoding, so a pre-execution failure surfaces ddev's own message.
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

    enum LifecycleCommand: String {
        case start, stop, restart
    }

    func perform(_ command: LifecycleCommand, for projectName: String) async throws(DDEVServiceError) {
        try await runLifecycleCommand(projectName, command.rawValue)
    }

    /// `ddev logs` has no JSON mode, so this is never decoded.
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

    /// Fire-and-forget - a missing `ddev`/failed handoff silently no-ops.
    func launchGUIClient(_ command: String, at approot: String) async {
        guard let path = await pathResolver.resolve() else { return }
        _ = try? await Shell.run(path, [command], currentDirectoryURL: URL(fileURLWithPath: approot, isDirectory: true))
    }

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

    /// A pre-execution fatal error is a single JSON log line on stderr; prefer its `msg` when present.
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
