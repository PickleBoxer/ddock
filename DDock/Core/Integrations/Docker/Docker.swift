import Foundation

/// Reachability detection for Docker. No execution here yet - DDock only ever needs to know
/// whether the daemon is up, never to run containers itself.
struct Docker: ToolIntegration {
    private let pathResolver: ExecutablePathResolver

    init(pathResolver: ExecutablePathResolver) {
        self.pathResolver = pathResolver
    }

    /// Always re-checked live, not cached - the CLI can be present while the daemon is down.
    func status() async -> ToolStatus {
        guard let path = await pathResolver.resolve() else { return .notInstalled }
        let result = try? await Shell.run(path, ["version"])
        return result?.exitCode == 0 ? .ready : .unreachable
    }
}
