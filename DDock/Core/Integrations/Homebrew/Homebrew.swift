import Foundation

/// Presence detection for Homebrew. No execution here yet - DDock only ever needs to know it's
/// installed, never to run formulae itself.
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
}
