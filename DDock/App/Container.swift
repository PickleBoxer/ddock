/// Composition root: constructed once in `AppDelegate`, injected explicitly wherever needed.
/// No `.shared` - not a service locator.
struct Container {
    let ddevService = DDEVService()
    let homebrewService = HomebrewService()
    let dockerService = DockerService()
    let windowRegistry = WindowRegistry()
}
