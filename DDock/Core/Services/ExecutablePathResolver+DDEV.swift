extension ExecutablePathResolver {
    /// The one list of ddev's common install paths - `Container` builds a single instance from
    /// this and shares it between `DDEVService` and `Toolchain`, so both agree on ddev's resolved
    /// path (and its cache) instead of each probing independently.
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
