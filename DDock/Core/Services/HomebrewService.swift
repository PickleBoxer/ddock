import Foundation

/// Detects whether Homebrew is installed. Path resolution goes through the shared
/// `ExecutablePathResolver` (see `.scratch/app-shell-composition/issues/04-tool-service-shape-consolidation.md`).
/// `final class`, not `struct` - see `DDEVService`'s doc comment for why.
final class HomebrewService: ToolDetecting {
    private let pathResolver = ExecutablePathResolver(
        commonPaths: [
            "/opt/homebrew/bin/brew",  // Apple Silicon Homebrew
            "/usr/local/bin/brew",     // Intel Mac Homebrew
            "/opt/local/bin/brew"      // MacPorts
        ],
        toolName: "brew"
    )

    func status() async -> ToolStatus {
        await pathResolver.resolve() != nil ? .ready : .notInstalled
    }
}
