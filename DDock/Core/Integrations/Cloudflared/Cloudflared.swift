import Foundation

/// Detection for `cloudflared`, DDEV's optional Cloudflare Tunnel share provider - unlike ngrok,
/// which ddev bundles/handles account-wise itself, cloudflared is a separate binary the user
/// installs on their own. Feature-scoped to sharing - deliberately not part of `Toolchain`/
/// `AllToolStatuses`, which only gates core dependencies (ddev/docker/homebrew).
struct Cloudflared: ToolIntegration {
    private let pathResolver: ExecutablePathResolver

    init(pathResolver: ExecutablePathResolver) {
        self.pathResolver = pathResolver
    }

    static func live() -> Cloudflared {
        Cloudflared(pathResolver: ExecutablePathResolver(
            commonPaths: [
                "/opt/homebrew/bin/cloudflared",  // Apple Silicon Homebrew
                "/usr/local/bin/cloudflared",     // Intel Mac Homebrew
                "/opt/local/bin/cloudflared"      // MacPorts
            ],
            toolName: "cloudflared"
        ))
    }

    func status() async -> ToolStatus {
        await pathResolver.resolve() != nil ? .ready : .notInstalled
    }
}
