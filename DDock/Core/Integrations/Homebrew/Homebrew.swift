import Foundation

enum HomebrewError: Error {
    case notInstalled
    case installFailed(message: String)
}

extension HomebrewError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .notInstalled:
            "Homebrew could not be found. Install it from brew.sh."
        case .installFailed(let message):
            message
        }
    }
}

/// Presence detection for Homebrew, plus running an install for the optional share providers
/// (`ngrok`/`cloudflared`) - the one thing this app installs on the user's behalf, since neither
/// ddev nor DDock can make those tunnels work without the binary present.
struct Homebrew: ToolIntegration {
    private let pathResolver: ExecutablePathResolver

    init(pathResolver: ExecutablePathResolver) {
        self.pathResolver = pathResolver
    }

    static func live() -> Homebrew {
        Homebrew(pathResolver: ExecutablePathResolver(
            commonPaths: [
                "/opt/homebrew/bin/brew",  // Apple Silicon Homebrew
                "/usr/local/bin/brew",     // Intel Mac Homebrew
                "/opt/local/bin/brew"      // MacPorts
            ],
            toolName: "brew"
        ))
    }

    func status() async -> ToolStatus {
        await pathResolver.resolve() != nil ? .ready : .notInstalled
    }

    /// Runs to completion before returning, matching every other command this app shells out to -
    /// no live progress streaming exists anywhere in DDock, so this doesn't invent one just for
    /// installing a small CLI tool. Never needs `sudo`: neither a formula nor a CLI-binary cask
    /// install requires elevated privileges on macOS. `cask: true` is required for `ngrok` - it
    /// ships only as a cask, not a formula, unlike `cloudflared`.
    func install(_ name: String, cask: Bool) async throws(HomebrewError) {
        guard let path = await pathResolver.resolve() else { throw .notInstalled }
        let arguments = cask ? ["install", "--cask", name] : ["install", name]
        let output: Shell.Output
        do {
            output = try await Shell.run(path, arguments)
        } catch {
            throw .installFailed(message: error.localizedDescription)
        }
        guard output.exitCode == 0 else {
            let message = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw .installFailed(message: message.isEmpty ? "brew \(arguments.joined(separator: " ")) exited with status \(output.exitCode)." : message)
        }
    }
}
