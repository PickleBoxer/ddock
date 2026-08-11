import Foundation

/// Shared low-level `Process` execution - `Toolchain`, `DDEVService`, and `ExecutablePathResolver`
/// all call through this instead of each constructing their own `Process`. Deliberately minimal:
/// no shell-string interpolation (always an executable path + argument array, never a shell
/// string), no timeouts, no streaming output - none of DDock's calls need either.
enum Shell {
    struct Output: Sendable {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    /// `@concurrent`, not just `nonisolated`: every call site either runs long enough to matter
    /// (DDEV lifecycle commands, tens of seconds) or happens often enough it shouldn't tie up the
    /// main actor (tool detection). `nonisolated` alone doesn't guarantee this project actually
    /// leaves the caller's actor - with `SWIFT_APPROACHABLE_CONCURRENCY` enabled, a plain
    /// `nonisolated async` function runs on the caller's actor by default, so this synchronous,
    /// blocking `Process` work would still execute on `@MainActor` where every caller lives.
    @concurrent
    nonisolated static func run(
        _ executable: String, _ arguments: [String], currentDirectoryURL: URL? = nil
    ) async throws -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let currentDirectoryURL {
            process.currentDirectoryURL = currentDirectoryURL
        }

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

        return Output(
            exitCode: process.terminationStatus,
            stdout: String(decoding: stdoutData, as: UTF8.self),
            stderr: String(decoding: stderrData, as: UTF8.self)
        )
    }
}
