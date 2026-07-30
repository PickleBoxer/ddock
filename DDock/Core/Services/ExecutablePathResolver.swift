import Foundation

/// Fixed-path-then-`which`-fallback probing, shared by `DDEVService`/`HomebrewService`/`DockerService`.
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
}
