import Foundation

/// The Project Config page's file-sourced fields (ticket 07) - declared values with no safe
/// command-based read at all (ADR-0010), read directly from `.ddev/config.yaml`. Every field
/// resolves to its "unset" value (empty list/string, or the documented `ddev` default for a
/// boolean) when its key is missing from the file, matching the pre-existing
/// `share_default_provider`-only read's "never throws" precedent, now extended to the full set.
/// Parsed by whichever `DDEVVersionStrategy` is current (ADR-0012) - this type itself is just the
/// result shape, not the parser.
nonisolated struct DDEVProjectConfigFileFields: Sendable, Equatable {
    var additionalHostnames: [String] = []
    var additionalFQDNs: [String] = []
    /// Defaults to `true` when absent - matches `ddev config`'s own documented default.
    var useDNSWhenPossible = true
    var composerVersion = ""
    var composerRoot = ""
    /// Defaults to `false` when absent - matches `ddev config`'s own documented default.
    var corepackEnable = false
    var webEnvironment: [String] = []
    var uploadDirs: [String] = []
    var shareDefaultProvider = ""
}
