/// A tool's availability, as reported by a `ToolDetecting` service.
///
/// `.unreachable` only ever comes from `DockerService` today (CLI present, daemon not running) -
/// `DDEVService`/`HomebrewService` only ever report `.notInstalled`/`.ready`, since a plain
/// binary either exists or it doesn't. The shared enum still covers all three so callers can
/// treat every service uniformly.
enum ToolStatus: Sendable {
    case notInstalled
    case unreachable
    case ready
}

/// Conformed to by `DDEVService`, `HomebrewService`, and `DockerService` so the composition root
/// and the onboarding disposition check can treat all three uniformly.
protocol ToolDetecting: Sendable {
    func status() async -> ToolStatus
}
