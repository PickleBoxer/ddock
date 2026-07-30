import Foundation

/// Detects whether Homebrew is installed. Reuses `DDEVService`'s exact fixed-path-then-`which`
/// strategy (own private copy, not a shared helper - see `.scratch/app-startup/issues/03-docker-service-design.md`'s
/// resolution against extracting one). `final class`, not `struct`: the resolved-path cache must
/// stay consistent across every holder, which value semantics would fork on copy.
final class HomebrewService: ToolDetecting {
    private let commonPaths = [
        "/opt/homebrew/bin/brew",  // Apple Silicon Homebrew
        "/usr/local/bin/brew",     // Intel Mac Homebrew
        "/opt/local/bin/brew"      // MacPorts
    ]

    private var resolvedPath: String?

    func status() async -> ToolStatus {
        await resolveExecutablePath() != nil ? .ready : .notInstalled
    }

    private func resolveExecutablePath() async -> String? {
        if let resolvedPath { return resolvedPath }

        if let found = commonPaths.first(where: FileManager.default.fileExists) {
            resolvedPath = found
            return found
        }

        guard let output = try? await run("/usr/bin/which", "brew") else { return nil }
        let path = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return nil }
        resolvedPath = path
        return path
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
