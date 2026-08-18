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
        let process = makeProcess(executable, arguments, currentDirectoryURL: currentDirectoryURL)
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
        let process = makeProcess(executable, arguments, currentDirectoryURL: nil)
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

    /// Fire-and-forget: spawns without waiting for exit, for callers that hand off immediately (e.g. `open -na`).
    static func launch(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        try process.run()
    }

    nonisolated private static func makeProcess(_ executable: String, _ arguments: [String], currentDirectoryURL: URL?) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let currentDirectoryURL {
            process.currentDirectoryURL = currentDirectoryURL
        }
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/opt/local/bin:" + (environment["PATH"] ?? "")
        process.environment = environment
        return process
    }
}
