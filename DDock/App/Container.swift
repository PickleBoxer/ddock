/// Composition root: constructed once in `AppDelegate`, injected explicitly wherever a tool
/// service is needed. Deliberately minimal - holds only the three `ToolDetecting` services, not
/// `ListModel` or any window controller (considered and rejected during design - see
/// `.scratch/app-startup/issues/04-composition-root-design.md`). No `.shared` - not a service
/// locator.
struct Container {
    let ddevService = DDEVService()
    let homebrewService = HomebrewService()
    let dockerService = DockerService()
}
