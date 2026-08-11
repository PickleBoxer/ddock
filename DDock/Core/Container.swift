/// Composition root: constructed once in `AppDelegate`, injected explicitly. No `.shared`.
struct Container {
    let ddevService: DDEVService
    let toolchain: Toolchain

    /// Shares one resolver so both services agree on ddev's cached path.
    init() {
        let ddevPathResolver = ExecutablePathResolver.ddev()
        ddevService = DDEVService(pathResolver: ddevPathResolver)
        toolchain = Toolchain(ddevPathResolver: ddevPathResolver)
    }
}
