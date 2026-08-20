/// Resolves the installed `ddev` binary's version once per launch and caches it for the session -
/// the same actor-based pattern as `UserEnvironment.shared` (ADR-0003), a deliberate second
/// exception to this project's usual explicit-injection-over-singletons convention, made for the
/// version-strategy seam (ADR-0012).
actor DDEVVersionResolver {
    static let shared = DDEVVersionResolver()

    private var ddev: DDEV?
    private var cachedVersion: DDEVVersion?

    private init() {}

    /// Resolved once per launch and reused - spawning `ddev version` just to pick a strategy isn't
    /// worth repeating on every caller. `DDEV.live()` is deferred to here, rather than a stored
    /// property initializer, because it's `@MainActor`-isolated and this actor isn't.
    func resolvedVersion() async -> DDEVVersion {
        if let cachedVersion { return cachedVersion }
        let resolvedDDEV: DDEV
        if let ddev {
            resolvedDDEV = ddev
        } else {
            resolvedDDEV = await DDEV.live()
            ddev = resolvedDDEV
        }
        let version = (try? await resolvedDDEV.version()) ?? .unknown
        cachedVersion = version
        return version
    }
}
