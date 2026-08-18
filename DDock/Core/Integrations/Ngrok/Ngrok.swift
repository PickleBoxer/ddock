import Foundation

enum NgrokError: Error {
    case notInstalled
    case commandFailed(message: String)
}

extension NgrokError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .notInstalled:
            "ngrok could not be found."
        case .commandFailed(let message):
            message
        }
    }
}

/// Detection for `ngrok`, DDEV's default share provider. ddev does not bundle it; the binary must
/// be installed separately (`brew install ngrok` - a cask, not a formula, see `isHomebrewCask`).
/// Feature-scoped to sharing, like `Cloudflared` - not part of `Toolchain`/`AllToolStatuses`.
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

    /// `ngrok config check` only validates YAML syntax - it reports "valid" even with no
    /// authtoken. Reads the `authtoken:` key directly instead, the same way
    /// `DDEV.projectShareDefaultProvider` reads `.ddev/config.yaml`.
    func isConfigured() -> Bool {
        guard let contents = try? String(contentsOf: Self.configURL, encoding: .utf8) else { return false }
        for line in contents.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("authtoken:") else { continue }
            let value = trimmed.dropFirst("authtoken:".count).trimmingCharacters(in: .whitespaces)
            return !value.isEmpty
        }
        return false
    }

    /// `ngrok config add-authtoken <token>` - overwrites `configURL`'s `authtoken:` key.
    func setAuthtoken(_ token: String) async throws(NgrokError) {
        guard let path = await pathResolver.resolve() else { throw .notInstalled }
        let output: Shell.Output
        do {
            output = try await Shell.run(path, ["config", "add-authtoken", token])
        } catch {
            throw .commandFailed(message: error.localizedDescription)
        }
        guard output.exitCode == 0 else {
            let message = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw .commandFailed(message: message.isEmpty ? "ngrok config add-authtoken exited with status \(output.exitCode)." : message)
        }
    }

    /// Validates the saved authtoken against ngrok's servers - `config check`/`diagnose` only
    /// check file syntax and network reachability, not auth. `ngrok http` is the only command
    /// that performs the real handshake: a bad token exits almost immediately, a good one keeps
    /// tunneling, so still running once the probe window elapses is the signal for "valid". The
    /// port never needs a real listener - auth happens before any local forwarding.
    func verifyAuthtoken() async -> CredentialCheck {
        guard let path = await pathResolver.resolve() else {
            return .invalid(message: "ngrok could not be found.")
        }
        let result: (exitCode: Int32?, stdout: String, stderr: String)
        do {
            result = try await Shell.runProbing(path, ["http", "56789", "--log", "stdout"], timeout: .seconds(3))
        } catch {
            return .invalid(message: error.localizedDescription)
        }
        guard result.exitCode != nil else { return .valid }
        return .invalid(message: Self.errorMessage(from: result.stdout + result.stderr))
    }

    /// The first `ERROR:` line - ngrok repeats the same failure across several lines (dashboard
    /// URL, error code, docs link); this feeds a compact tooltip, not a wall of text.
    private static func errorMessage(from output: String) -> String {
        let firstLine = output.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .compactMap { line -> String? in
                guard line.hasPrefix("ERROR:") else { return nil }
                let value = line.dropFirst("ERROR:".count).trimmingCharacters(in: .whitespaces)
                return value.isEmpty ? nil : value
            }
            .first
        return firstLine ?? "ngrok rejected the saved authtoken."
    }

    private static let configURL = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/ngrok/ngrok.yml")
}
