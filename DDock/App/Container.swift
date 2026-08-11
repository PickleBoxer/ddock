/// Composition root: constructed once in `AppDelegate`, injected explicitly wherever needed.
/// No `.shared` - not a service locator.
struct Container {
    let ddevService: DDEVService
    let toolchain: Toolchain

    /// Both services need ddev's resolved path; constructing one `ExecutablePathResolver` here
    /// and injecting it into both means they share its cache instead of probing independently.
    init() {
        let ddevPathResolver = ExecutablePathResolver.ddev()
        ddevService = DDEVService(pathResolver: ddevPathResolver)
        toolchain = Toolchain(ddevPathResolver: ddevPathResolver)
    }
}
