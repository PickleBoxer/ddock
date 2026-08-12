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
    enum Tool: CaseIterable, Hashable {
        case homebrew
        case docker
        case ddev

        /// Declaration order doubles as onboarding's display order - each tool depends on the one before it.
        var displayName: String {
            switch self {
            case .homebrew: "Homebrew"
            case .docker: "Docker"
            case .ddev: "DDEV"
            }
        }

        var installURL: URL {
            switch self {
            case .homebrew: URL(string: "https://brew.sh")!
            case .docker: URL(string: "https://www.docker.com/products/docker-desktop")!
            case .ddev: URL(string: "https://ddev.com/get-started")!
            }
        }
    }

    private let ddevPathResolver: ExecutablePathResolver
    private let dockerPathResolver: ExecutablePathResolver
    private let homebrewPathResolver: ExecutablePathResolver

    init(
        ddevPathResolver: ExecutablePathResolver,
        dockerPathResolver: ExecutablePathResolver,
        homebrewPathResolver: ExecutablePathResolver
    ) {
        self.ddevPathResolver = ddevPathResolver
        self.dockerPathResolver = dockerPathResolver
        self.homebrewPathResolver = homebrewPathResolver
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

    func status(for tool: Toolchain.Tool) -> ToolStatus {
        switch tool {
        case .homebrew: homebrew
        case .docker: docker
        case .ddev: ddev
        }
    }
}
