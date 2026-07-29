import Foundation

enum DDEVServiceError: LocalizedError {
    case notInstalled

    var errorDescription: String? {
        "DDEV could not be found. Install it via Homebrew or from ddev.com."
    }
}

enum DDEVService {
    private static let commonPaths = [
        "/opt/homebrew/bin/ddev",  // Apple Silicon Homebrew
        "/usr/local/bin/ddev",     // Intel Mac Homebrew / Manual
        "/opt/local/bin/ddev"      // MacPorts
    ]

    private static var resolvedPath: String?

    static func isInstalled() async -> Bool {
        await resolveExecutablePath() != nil
    }

    static func fetchProjects() async throws -> [DDEVProject] {
        guard let path = await resolveExecutablePath() else {
            throw DDEVServiceError.notInstalled
        }
        let output = try await run(path, "list", "-j")
        let response = try JSONDecoder().decode(DDEVListResponse.self, from: Data(output.utf8))
        return response.raw
    }

    private static func resolveExecutablePath() async -> String? {
        if let resolvedPath { return resolvedPath }

        if let found = commonPaths.first(where: FileManager.default.fileExists) {
            resolvedPath = found
            return found
        }

        guard let output = try? await run("/usr/bin/which", "ddev") else { return nil }
        let path = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return nil }
        resolvedPath = path
        return path
    }

    private static func run(_ executable: String, _ arguments: String...) async throws -> String {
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
}
