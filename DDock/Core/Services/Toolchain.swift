import Foundation

/// A tool's availability, as reported by `Toolchain`.
///
/// `.unreachable` only ever comes back for `.docker` (CLI present, daemon not running) - `.ddev`
/// and `.homebrew` only ever report `.notInstalled`/`.ready`, since a plain binary either exists
/// or it doesn't. The shared enum still covers all three so callers treat them uniformly.
enum ToolStatus: Sendable {
    case notInstalled
    case unreachable
    case ready
}

/// Detects whether ddev, docker, and homebrew are installed and reachable - one type dispatching
/// on an enum, not a class per tool, modeled on
/// [phpmon's `Toolchain`](https://github.com/nicoverbruggen/phpmon/blob/main/phpmon/Domain/App/Toolchain.swift).
/// Detection-only: actual DDEV command execution (fetch/describe/lifecycle) lives in
/// `DDEVService`, a separate, execution-only type - this type only ever answers "is it there and
/// working."
///
/// `final class`, not `struct`: each tool's resolved path is cached in its `ExecutablePathResolver`
/// and must stay consistent across every holder, which value semantics would fork on copy.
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
            // Only the resolved path is cached; reachability is always re-checked live below, so
            // a later call reflects reality if the user starts Docker mid-session.
            guard let path = await dockerPathResolver.resolve() else { return .notInstalled }
            // Exit code is the reliable signal (0 = reachable, nonzero = CLI present but daemon
            // unreachable) - stderr text has changed across CLI versions, and each provider
            // defaults to a different socket path, so neither is a stable check.
            let result = try? await Shell.run(path, ["version"])
            return result?.exitCode == 0 ? .ready : .unreachable
        }
    }

    /// All three tools' status, checked concurrently - `OnboardingDisposition` and
    /// `OnboardingWizardView` each independently typed out this same `async let` trio before this
    /// existed.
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
