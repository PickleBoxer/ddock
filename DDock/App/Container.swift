/// Composition root: constructed once in `AppDelegate`, injected explicitly wherever needed.
/// No `.shared` - not a service locator.
struct Container {
    let ddevService = DDEVService()
    let toolchain = Toolchain()
    let windowRegistry = WindowRegistry()
}
