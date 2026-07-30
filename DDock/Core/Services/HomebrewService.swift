import Foundation

/// Detects whether Homebrew is installed via the shared `ExecutablePathResolver`.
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
