import Foundation

/// Detects whether a container runtime is installed and reachable - generic across Docker
/// Desktop, OrbStack, and Colima (see `.scratch/app-startup/research/docker-detection.md`), not
/// Docker-Desktop-specific. `final class`, not `struct` - see `DDEVService`'s doc comment for why.
final class DockerService: ToolDetecting {
    /// Path resolution goes through the shared `ExecutablePathResolver` (see
    /// `.scratch/app-shell-composition/issues/04-tool-service-shape-consolidation.md`); reachability
    /// is always re-checked live below, so a later call reflects reality if the user starts Docker
    /// mid-session.
    private let pathResolver = ExecutablePathResolver(
        commonPaths: [
            "/opt/homebrew/bin/docker",
            "/usr/local/bin/docker",
            "/opt/local/bin/docker",
            NSString(string: "~/.orbstack/bin/docker").expandingTildeInPath
        ],
        toolName: "docker"
    )

    func status() async -> ToolStatus {
        guard let path = await pathResolver.resolve() else { return .notInstalled }

        // Exit code is the reliable signal (0 = reachable, nonzero = CLI present but daemon
        // unreachable) - stderr text has changed across CLI versions, and each provider defaults
        // to a different socket path, so neither is a stable check.
        return await runExitCode(path, "version") == 0 ? .ready : .unreachable
    }

    private func runExitCode(_ executable: String, _ arguments: String...) async -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        guard (try? process.run()) != nil else { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
