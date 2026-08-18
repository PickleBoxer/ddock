import Foundation

/// Detection for `cloudflared`, DDEV's optional Cloudflare Tunnel share provider - like ngrok, a
/// separate binary the user installs themselves (ddev bundles neither). Feature-scoped to
/// sharing - deliberately not part of `Toolchain`/`AllToolStatuses`, which only gates core
/// dependencies (ddev/docker/homebrew).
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

    /// `cloudflared tunnel login`'s one artifact. Only relevant for named/custom-domain tunnels -
    /// anonymous quick tunnels need no login.
    func isConfigured() -> Bool {
        FileManager.default.fileExists(atPath: Self.certPath)
    }

    /// Validates the saved cert against Cloudflare's API - `isConfigured()` only checks the file
    /// exists. Read-only; opens no tunnel.
    func verifyLogin() async -> CredentialCheck {
        guard let path = await pathResolver.resolve() else {
            return .invalid(message: "cloudflared could not be found.")
        }
        let output: Shell.Output
        do {
            output = try await Shell.run(path, ["tunnel", "list"])
        } catch {
            return .invalid(message: error.localizedDescription)
        }
        guard output.exitCode == 0 else {
            let message = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return .invalid(message: message.isEmpty ? "cloudflared tunnel list exited with status \(output.exitCode)." : message)
        }
        return .valid
    }

    private static let certPath = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".cloudflared/cert.pem").path
}
