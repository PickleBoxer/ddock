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
/// which value semantics would fork on copy.
final class DDEVService: ToolDetecting {
    private let pathResolver = ExecutablePathResolver(
        commonPaths: [
            "/opt/homebrew/bin/ddev",  // Apple Silicon Homebrew
            "/usr/local/bin/ddev",     // Intel Mac Homebrew / Manual
            "/opt/local/bin/ddev"      // MacPorts
        ],
        toolName: "ddev"
    )

    func status() async -> ToolStatus {
        await pathResolver.resolve() != nil ? .ready : .notInstalled
    }

    func fetchProjects() async throws(DDEVServiceError) -> [DDEVProject] {
        guard let path = await pathResolver.resolve() else {
            throw .notInstalled
        }
        do {
            let output = try await run(path, "list", "-j")
            return try JSONDecoder().decode(DDEVListResponse.self, from: Data(output.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    func describe(_ projectName: String) async throws(DDEVServiceError) -> DDEVProjectDetail {
        guard let path = await pathResolver.resolve() else {
            throw .notInstalled
        }
        do {
            let output = try await run(path, "describe", projectName, "-j")
            return try JSONDecoder().decode(DDEVDescribeResponse.self, from: Data(output.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    private func run(_ executable: String, _ arguments: String...) async throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/opt/local/bin:" + (environment["PATH"] ?? "")
        process.environment = environment

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        try process.run()
        let data = try pipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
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
        do {
            return try await Self.runToCompletion(path, "logs", projectName, "-s", service, "--tail", String(tail))
        } catch let failure as CommandFailure {
            throw .commandFailed(message: failure.message)
        } catch {
            throw .commandFailed(message: error.localizedDescription)
        }
    }

    /// `start`/`stop`/`restart` share this shape: no JSON requested at all (their `-j` output is
    /// an unstructured JSON-lines log stream, not worth parsing - see `docs/ddev.md`), success or
    /// failure decided purely by exit code.
    private func runLifecycleCommand(_ projectName: String, _ command: String) async throws(DDEVServiceError) {
        guard let path = await pathResolver.resolve() else { throw .notInstalled }
        do {
            _ = try await Self.runToCompletion(path, command, projectName)
        } catch let failure as CommandFailure {
            throw .commandFailed(message: failure.message)
        } catch {
            throw .commandFailed(message: error.localizedDescription)
        }
    }

    /// `@concurrent`, not just `nonisolated`: `start`/`restart` can run for tens of seconds, and
    /// blocking the main actor that long would freeze the entire app, not just one row - see
    /// `docs/ddev.md`'s Concurrency section. `nonisolated` alone doesn't guarantee this project
    /// actually leaves the caller's actor - with `SWIFT_APPROACHABLE_CONCURRENCY` enabled, a plain
    /// `nonisolated async` function runs on the caller's actor by default, so this synchronous,
    /// blocking `Process` work would still execute on `@MainActor` where every caller lives.
    /// `@concurrent` forces genuine execution on the concurrent thread pool regardless of caller.
    /// Safe to detach because, unlike `run(_:_:)` above, nothing here touches a
    /// main-actor-isolated `Decodable` type; it's plain exit-code-and-text handling. `static`, not
    /// an instance method, so it can't accidentally capture `self` and re-introduce isolation.
    @concurrent
    private nonisolated static func runToCompletion(
        _ executable: String, _ arguments: String...
    ) async throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/opt/local/bin:" + (environment["PATH"] ?? "")
        process.environment = environment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()
        let stdoutData = try stdoutPipe.fileHandleForReading.readToEnd() ?? Data()
        let stderrData = try stderrPipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let message = stripANSIEscapeCodes(String(decoding: stderrData, as: UTF8.self))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw CommandFailure(
                message: message.isEmpty ? "ddev exited with status \(process.terminationStatus)." : message
            )
        }
        return String(decoding: stdoutData, as: UTF8.self)
    }

    private nonisolated static func stripANSIEscapeCodes(_ string: String) -> String {
        string.replacingOccurrences(of: #"\u{1B}\[[0-9;]*m"#, with: "", options: .regularExpression)
    }
}

/// Plain `Sendable` error for `runToCompletion`'s nonisolated boundary - kept separate from
/// `DDEVServiceError` itself so that type doesn't need a `Sendable` conformance just to cross it.
private struct CommandFailure: Error, Sendable {
    let message: String
}
