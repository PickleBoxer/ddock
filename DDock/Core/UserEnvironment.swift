import Foundation

/// Resolves the `PATH` the user would actually see in a terminal - sourced from their login
/// shell's own profile (`.zshrc`/`.zprofile`/etc: nvm, asdf, direnv, custom Homebrew prefixes) -
/// rather than guessed from a fixed list of common install locations. An actor because the
/// resolved value is cached and shared across every concurrent `Shell` call.
actor UserEnvironment {
    static let shared = UserEnvironment()

    private var cachedPATH: String?

    private init() {}

    /// Resolved once per launch and reused - starting a login shell just to read its profile is
    /// too slow to repeat on every command.
    func resolvedPATH() async -> String {
        if let cachedPATH { return cachedPATH }
        let path = await Self.resolvePATH(shell: Shell.userShellPath)
        cachedPATH = path
        return path
    }

    /// Launches the user's login shell once to capture `$PATH` exactly as their terminal would
    /// see it. Times out and falls back to the system PATH (no user profile) if the shell hangs
    /// or fails - a slow or broken shell profile shouldn't block DDock from finding `ddev`/`docker`.
    private static func resolvePATH(shell: String, timeout: Duration = .seconds(3)) async -> String {
        async let systemPATH = systemPATHFromPathHelper()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["--login", "-ilc", "echo $PATH"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return await systemPATH
        }

        let exitedOnItsOwn = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                process.waitUntilExit()
                return true
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            let result = await group.next() ?? false
            if !result, process.isRunning {
                process.terminate()
            }
            group.cancelAll()
            return result
        }

        guard exitedOnItsOwn else { return await systemPATH }

        let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? await systemPATH : path
    }

    /// `path_helper` builds the system default PATH from `/etc/paths` and `/etc/paths.d/*`
    /// without touching the user's shell profile - a fast, safe fallback that should always work.
    private static func systemPATHFromPathHelper() async -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/libexec/path_helper")
        process.arguments = ["-s"]
        let pipe = Pipe()
        process.standardOutput = pipe
        do {
            try process.run()
        } catch {
            return ""
        }
        process.waitUntilExit()

        let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        let output = String(decoding: data, as: UTF8.self)

        // Output format: PATH="/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"; export PATH;
        guard let start = output.range(of: "\"")?.upperBound,
            let end = output[start...].range(of: "\"")?.lowerBound
        else { return "" }
        return String(output[start..<end])
    }
}
