import Foundation

/// The installed `ddev` binary's own reported version, parsed from `ddev version -j`'s
/// `"DDEV version"` field (e.g. `"v1.25.2"`) - used to pick the version strategy (ADR-0012).
nonisolated struct DDEVVersion: Sendable, Decodable, Equatable {
    let value: String

    enum CodingKeys: String, CodingKey {
        case value = "DDEV version"
    }
}

nonisolated extension DDEVVersion {
    /// Used when `ddev version -j` fails outright (not installed, spawn failure) - ADR-0012:
    /// falling outside a known version isn't a distinct failure mode, so resolution always
    /// produces some value rather than surfacing a separate "couldn't detect version" state.
    static let unknown = DDEVVersion(value: "unknown")
}

/// `ddev version -j` wraps its payload the same way `list -j`/`describe -j` do.
struct DDEVVersionResponse: Sendable, Decodable {
    let raw: DDEVVersion
}
