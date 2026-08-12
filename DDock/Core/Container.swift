import Foundation

/// Composition root: constructed once in `AppDelegate`, injected explicitly. No `.shared`.
struct Container {
    let ddev: DDEV
    let toolchain: Toolchain

    /// Every tool's resolver is built here, then handed to whichever type(s) need it - `ddev`'s
    /// is also given to `Toolchain` so both agree on its cached path.
    init() {
        let ddevPathResolver = ExecutablePathResolver(
            commonPaths: [
                "/opt/homebrew/bin/ddev",  // Apple Silicon Homebrew
                "/usr/local/bin/ddev",     // Intel Mac Homebrew / Manual
                "/opt/local/bin/ddev"      // MacPorts
            ],
            toolName: "ddev"
        )
        let dockerPathResolver = ExecutablePathResolver(
            commonPaths: [
                "/opt/homebrew/bin/docker",   // Apple Silicon Homebrew
                "/usr/local/bin/docker",      // Intel Mac Homebrew
                "/opt/local/bin/docker",      // MacPorts
                NSString(string: "~/.orbstack/bin/docker").expandingTildeInPath
            ],
            toolName: "docker"
        )
        let homebrewPathResolver = ExecutablePathResolver(
            commonPaths: [
                "/opt/homebrew/bin/brew",  // Apple Silicon Homebrew
                "/usr/local/bin/brew",     // Intel Mac Homebrew
                "/opt/local/bin/brew"      // MacPorts
            ],
            toolName: "brew"
        )

        ddev = DDEV(pathResolver: ddevPathResolver)
        toolchain = Toolchain(
            ddev: ddev,
            docker: Docker(pathResolver: dockerPathResolver),
            homebrew: Homebrew(pathResolver: homebrewPathResolver)
        )
    }
}
