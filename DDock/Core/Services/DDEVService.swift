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
    private let pathResolver = ExecutablePathResolver(
        commonPaths: [
            "/opt/homebrew/bin/ddev",  // Apple Silicon Homebrew
            "/usr/local/bin/ddev",     // Intel Mac Homebrew / Manual
            "/opt/local/bin/ddev"      // MacPorts
        ],
        toolName: "ddev"
    )

    func fetchProjects() async throws(DDEVServiceError) -> [DDEVProject] {
        guard let path = await pathResolver.resolve() else {
            throw .notInstalled
        }
        do {
            let output = try await Shell.run(path, ["list", "-j"])
            return try JSONDecoder().decode(DDEVListResponse.self, from: Data(output.stdout.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    func describe(_ projectName: String) async throws(DDEVServiceError) -> DDEVProjectDetail {
        guard let path = await pathResolver.resolve() else {
            throw .notInstalled
        }
        do {
            let output = try await Shell.run(path, ["describe", projectName, "-j"])
            return try JSONDecoder().decode(DDEVDescribeResponse.self, from: Data(output.stdout.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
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

    private static func failureMessage(from output: Shell.Output) -> String {
        let message = stripANSIEscapeCodes(output.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? "ddev exited with status \(output.exitCode)." : message
    }

    private static func stripANSIEscapeCodes(_ string: String) -> String {
        string.replacingOccurrences(of: #"\u{1B}\[[0-9;]*m"#, with: "", options: .regularExpression)
    }
}
