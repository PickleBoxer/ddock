import Foundation

/// Fixed-path-then-`which`-fallback probing.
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

        guard let output = try? await Shell.run("/usr/bin/which", [toolName]) else { return nil }
        let path = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return nil }
        resolvedPath = path
        return path
    }

    /// The Apple Silicon Homebrew / Intel Homebrew / MacPorts install-location triad every CLI
    /// tool this app shells out to might be found at, keyed off its binary name.
    static func standardHomebrewPaths(for toolName: String) -> [String] {
        [
            "/opt/homebrew/bin/\(toolName)",
            "/usr/local/bin/\(toolName)",
            "/opt/local/bin/\(toolName)"
        ]
    }
}
