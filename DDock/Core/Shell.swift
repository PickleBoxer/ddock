import Foundation

/// The one place that constructs a `Process` - always an executable path + argument array, never a shell string.
enum Shell {
    struct Output: Sendable {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    /// `@concurrent`: `nonisolated` alone doesn't leave the main actor under this project's approachable-concurrency settings.
    @concurrent
    nonisolated static func run(
        _ executable: String, _ arguments: [String], currentDirectoryURL: URL? = nil
    ) async throws -> Output {
        let path = await UserEnvironment.shared.resolvedPATH()
        let process = makeProcess(executable, arguments, currentDirectoryURL: currentDirectoryURL, path: path)
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()
        let stdoutData = try stdoutPipe.fileHandleForReading.readToEnd() ?? Data()
        let stderrData = try stderrPipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()

        return Output(
            exitCode: process.terminationStatus,
            stdout: String(decoding: stdoutData, as: UTF8.self),
            stderr: String(decoding: stderrData, as: UTF8.self)
        )
    }

    /// For probing a process that only exits on failure and otherwise runs forever on success
    /// (e.g. `ngrok http`). Terminates `executable` if it hasn't exited within `timeout`. A `nil`
    /// `exitCode` means it was still running when the timeout fired.
    @concurrent
    nonisolated static func runProbing(
        _ executable: String, _ arguments: [String], timeout: Duration
    ) async throws -> (exitCode: Int32?, stdout: String, stderr: String) {
        let path = await UserEnvironment.shared.resolvedPATH()
        let process = makeProcess(executable, arguments, currentDirectoryURL: nil, path: path)
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()

        // `terminate()` must fire inside the group, before it returns: `withTaskGroup` waits for
        // every child task regardless of `cancelAll()`, so the still-blocked `waitUntilExit()`
        // task needs the process actually killed to unblock.
        let exitedOnItsOwn = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                process.waitUntilExit()
                return true
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            let result = await group.next() ?? false
            if !result, process.isRunning {
                process.terminate()
            }
            group.cancelAll()
            return result
        }

        let stdoutData = try stdoutPipe.fileHandleForReading.readToEnd() ?? Data()
        let stderrData = try stderrPipe.fileHandleForReading.readToEnd() ?? Data()

        return (
            exitedOnItsOwn ? process.terminationStatus : nil,
            String(decoding: stdoutData, as: UTF8.self),
            String(decoding: stderrData, as: UTF8.self)
        )
    }

    /// A `run` failure - either the process itself couldn't be spawned, or it exited non-zero.
    /// Callers catch this and wrap `message` into their own domain error, since each tool
    /// integration owns its error type.
    struct CommandError: Error {
        let message: String
    }

    /// Runs `executable`, turning a spawn failure or non-zero exit code into one `CommandError` -
    /// the "run, check the exit code, trim stderr into a fallback message" shape repeated
    /// near-identically across the simpler tool integrations (`Homebrew.install`,
    /// `Ngrok.setAuthtoken`, `Cloudflared.verifyLogin`). `commandDescription` names the command in
    /// the fallback message used only when stderr is empty (e.g. "brew install ngrok exited with
    /// status 1."), and is passed explicitly rather than reconstructed from `arguments` since some
    /// callers' arguments carry a secret (e.g. an authtoken) that must never end up in a message.
    @concurrent
    nonisolated static func runToolCommand(
        _ executable: String, _ arguments: [String], commandDescription: String
    ) async throws(CommandError) -> Output {
        let output: Output
        do {
            output = try await run(executable, arguments)
        } catch {
            throw CommandError(message: error.localizedDescription)
        }
        guard output.exitCode == 0 else {
            let trimmed = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw CommandError(message: trimmed.isEmpty ? "\(commandDescription) exited with status \(output.exitCode)." : trimmed)
        }
        return output
    }

    /// Fire-and-forget: spawns without waiting for exit, for callers that hand off immediately (e.g. `open -na`).
    static func launch(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        try process.run()
    }

    nonisolated private static func makeProcess(
        _ executable: String, _ arguments: [String], currentDirectoryURL: URL?, path: String
    ) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let currentDirectoryURL {
            process.currentDirectoryURL = currentDirectoryURL
        }
        var environment = ProcessInfo.processInfo.environment
        // Appended after the user's real PATH as a safety net, not the primary source - covers
        // the rare case where resolving it via the login shell comes back empty.
        environment["PATH"] = path + ":/opt/homebrew/bin:/usr/local/bin:/opt/local/bin"
        process.environment = environment
        return process
    }

    /// The user's login shell, as set via `chsh` - read from the account record rather than the
    /// `$SHELL` environment variable, since GUI apps launched through LaunchServices don't
    /// reliably inherit login-shell environment variables.
    static var userShellPath: String {
        guard let passwd = getpwuid(getuid()), let shell = passwd.pointee.pw_shell else {
            return "/bin/zsh"
        }
        return String(cString: shell)
    }
}
