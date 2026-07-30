import Foundation

/// Shared fixed-path-then-`which`-fallback probing strategy, used by `DDEVService`,
/// `HomebrewService`, and `DockerService` - the one piece of their detection logic that was
/// genuinely identical across all three (see `.scratch/app-shell-composition/issues/04-tool-service-shape-consolidation.md`).
/// Each service's own `run`/`status` behavior stays separate; this only resolves and caches a path.
/// `final class`, not `struct` - see `DDEVService`'s doc comment for why.
final class ExecutablePathResolver {
    private let commonPaths: [String]
    private let toolName: String
    private var resolvedPath: String?

    init(commonPaths: [String], toolName: String) {
        self.commonPaths = commonPaths
        self.toolName = toolName
    }

    func resolve() async -> String? {
        if let resolvedPath { return resolvedPath }

        if let found = commonPaths.first(where: FileManager.default.fileExists) {
            resolvedPath = found
            return found
        }

        guard let output = try? await which() else { return nil }
        let path = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return nil }
        resolvedPath = path
        return path
    }

    private func which() async throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        process.arguments = [toolName]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        try process.run()
        let data = try pipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
