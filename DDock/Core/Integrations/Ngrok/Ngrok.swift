import Foundation

/// Detection for `ngrok`, DDEV's default share provider. Despite ddev handling ngrok tunnels
/// itself once running, the `ngrok` binary still has to be installed on the host separately
/// (`brew install ngrok`) - ddev does not bundle or auto-download it. Feature-scoped to sharing,
/// like `Cloudflared` - deliberately not part of `Toolchain`/`AllToolStatuses`.
struct Ngrok: ToolIntegration {
    private let pathResolver: ExecutablePathResolver

    init(pathResolver: ExecutablePathResolver) {
        self.pathResolver = pathResolver
    }

    static func live() -> Ngrok {
        Ngrok(pathResolver: ExecutablePathResolver(
            commonPaths: [
                "/opt/homebrew/bin/ngrok",  // Apple Silicon Homebrew
                "/usr/local/bin/ngrok",     // Intel Mac Homebrew
                "/opt/local/bin/ngrok"      // MacPorts
            ],
            toolName: "ngrok"
        ))
    }

    func status() async -> ToolStatus {
        await pathResolver.resolve() != nil ? .ready : .notInstalled
    }
}
