import Foundation

/// Detects whether ddev, docker, and homebrew are installed and reachable. Execution lives in `DDEV`.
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

        /// Matches the `toolName` each tool's `ExecutablePathResolver` was built with - the key
        /// `ToolPathOverrides` is stored under.
        var executableName: String {
            switch self {
            case .homebrew: "brew"
            case .docker: "docker"
            case .ddev: "ddev"
            }
        }
    }

    private let ddev: DDEV
    private let docker: Docker
    private let homebrew: Homebrew

    init(ddev: DDEV, docker: Docker, homebrew: Homebrew) {
        self.ddev = ddev
        self.docker = docker
        self.homebrew = homebrew
    }

    func status(_ tool: Tool) async -> ToolStatus {
        switch tool {
        case .ddev: await ddev.status()
        case .docker: await docker.status()
        case .homebrew: await homebrew.status()
        }
    }

    func checkAll() async -> AllToolStatuses {
        async let ddevStatus = status(.ddev)
        async let homebrewStatus = status(.homebrew)
        async let dockerStatus = status(.docker)
        return await AllToolStatuses(ddev: ddevStatus, homebrew: homebrewStatus, docker: dockerStatus)
    }
}
