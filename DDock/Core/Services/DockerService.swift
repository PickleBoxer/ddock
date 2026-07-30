import Foundation

/// Detects whether a container runtime is installed and reachable - generic across Docker
/// Desktop, OrbStack, and Colima (see `.scratch/app-startup/research/docker-detection.md`), not
/// Docker-Desktop-specific. `final class`, not `struct`: the resolved-path cache must stay
/// consistent across every holder.
final class DockerService: ToolDetecting {
    private let commonPaths = [
        "/opt/homebrew/bin/docker",
        "/usr/local/bin/docker",
        "/opt/local/bin/docker",
        NSString(string: "~/.orbstack/bin/docker").expandingTildeInPath
    ]

    /// Only the resolved *path* is cached - reachability is always re-checked live below, so a
    /// later call reflects reality if the user starts Docker mid-session.
    private var resolvedPath: String?

    func status() async -> ToolStatus {
        guard let path = await resolveExecutablePath() else { return .notInstalled }

        // Exit code is the reliable signal (0 = reachable, nonzero = CLI present but daemon
        // unreachable) - stderr text has changed across CLI versions, and each provider defaults
        // to a different socket path, so neither is a stable check.
        return await runExitCode(path, "version") == 0 ? .ready : .unreachable
    }

    private func resolveExecutablePath() async -> String? {
        if let resolvedPath { return resolvedPath }

        if let found = commonPaths.first(where: FileManager.default.fileExists) {
            resolvedPath = found
            return found
        }

        guard let output = try? await run("/usr/bin/which", "docker") else { return nil }
        let path = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return nil }
        resolvedPath = path
        return path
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

    private func run(_ executable: String, _ arguments: String...) async throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        try process.run()
        let data = try pipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
