extension ExecutablePathResolver {
    static func ddev() -> ExecutablePathResolver {
        ExecutablePathResolver(
            commonPaths: [
                "/opt/homebrew/bin/ddev",  // Apple Silicon Homebrew
                "/usr/local/bin/ddev",     // Intel Mac Homebrew / Manual
                "/opt/local/bin/ddev"      // MacPorts
            ],
            toolName: "ddev"
        )
    }
}
