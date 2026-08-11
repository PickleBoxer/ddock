import Foundation

/// `.unreachable` only ever applies to `.docker` (CLI present, daemon not running).
enum ToolStatus: Sendable {
    case notInstalled
    case unreachable
    case ready
}

/// Detects whether ddev, docker, and homebrew are installed and reachable. Execution lives in `DDEVService`.
///
/// `final class`, not `struct`: cached resolver state must stay consistent across holders.
final class Toolchain {
    enum Tool {
        case ddev
        case docker
        case homebrew
    }

    private let ddevPathResolver: ExecutablePathResolver

    private let dockerPathResolver = ExecutablePathResolver(
        commonPaths: [
            "/opt/homebrew/bin/docker",
            "/usr/local/bin/docker",
            "/opt/local/bin/docker",
            NSString(string: "~/.orbstack/bin/docker").expandingTildeInPath
        ],
        toolName: "docker"
    )

    private let homebrewPathResolver = ExecutablePathResolver(
        commonPaths: [
            "/opt/homebrew/bin/brew",  // Apple Silicon Homebrew
            "/usr/local/bin/brew",     // Intel Mac Homebrew
            "/opt/local/bin/brew"      // MacPorts
        ],
        toolName: "brew"
    )

    init(ddevPathResolver: ExecutablePathResolver) {
        self.ddevPathResolver = ddevPathResolver
    }

    func status(_ tool: Tool) async -> ToolStatus {
        switch tool {
        case .ddev:
            return await ddevPathResolver.resolve() != nil ? .ready : .notInstalled
        case .homebrew:
            return await homebrewPathResolver.resolve() != nil ? .ready : .notInstalled
        case .docker:
            // Reachability is always re-checked live, not cached.
            guard let path = await dockerPathResolver.resolve() else { return .notInstalled }
            let result = try? await Shell.run(path, ["version"])
            return result?.exitCode == 0 ? .ready : .unreachable
        }
    }

    func checkAll() async -> AllToolStatuses {
        async let ddevStatus = status(.ddev)
        async let homebrewStatus = status(.homebrew)
        async let dockerStatus = status(.docker)
        return await AllToolStatuses(ddev: ddevStatus, homebrew: homebrewStatus, docker: dockerStatus)
    }
}

struct AllToolStatuses: Sendable {
    let ddev: ToolStatus
    let homebrew: ToolStatus
    let docker: ToolStatus
}
