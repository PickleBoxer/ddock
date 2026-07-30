import Foundation

enum DDEVServiceError: Error {
    case notInstalled
    case invalidOutput(underlying: any Error)
}

extension DDEVServiceError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .notInstalled:
            "DDEV could not be found. Install it via Homebrew or from ddev.com."
        case .invalidOutput(let underlying):
            "DDEV returned output DDock couldn't understand: \(underlying.localizedDescription)"
        }
    }
}

/// `final class`, not `struct`: the resolved-path cache must stay consistent across every holder
/// (injected via `Container`), which value semantics would fork on copy.
final class DDEVService: ToolDetecting {
    private let commonPaths = [
        "/opt/homebrew/bin/ddev",  // Apple Silicon Homebrew
        "/usr/local/bin/ddev",     // Intel Mac Homebrew / Manual
        "/opt/local/bin/ddev"      // MacPorts
    ]

    private var resolvedPath: String?

    func status() async -> ToolStatus {
        await resolveExecutablePath() != nil ? .ready : .notInstalled
    }

    func fetchProjects() async throws(DDEVServiceError) -> [DDEVProject] {
        guard let path = await resolveExecutablePath() else {
            throw .notInstalled
        }
        do {
            let output = try await run(path, "list", "-j")
            return try JSONDecoder().decode(DDEVListResponse.self, from: Data(output.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    func describe(_ projectName: String) async throws(DDEVServiceError) -> DDEVProjectDetail {
        guard let path = await resolveExecutablePath() else {
            throw .notInstalled
        }
        do {
            let output = try await run(path, "describe", projectName, "-j")
            return try JSONDecoder().decode(DDEVDescribeResponse.self, from: Data(output.utf8)).raw
        } catch {
            throw .invalidOutput(underlying: error)
        }
    }

    private func resolveExecutablePath() async -> String? {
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

    private func run(_ executable: String, _ arguments: String...) async throws -> String {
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
