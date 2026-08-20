/// Isolates whatever could differ between DDEV releases behind one conformance per supported
/// version: which command arguments `DDEV.swift` constructs, and how to interpret `config.yaml`'s
/// schema for the Project Config page's file-sourced fields (ticket 07). Exactly one conformance
/// exists today, covering the currently-documented DDEV version (confirmed live against v1.25.2) -
/// a future release changing either surface becomes a new conformance rather than edits scattered
/// through existing decode/command code (ADR-0012). Falling outside every known conformance's
/// version range isn't a distinct failure mode - callers pick this one regardless, and any real
/// divergence surfaces as an ordinary decode/command failure later.
protocol DDEVVersionStrategy: Sendable {}

/// The one strategy conformance that exists today, covering the currently-documented DDEV version.
struct DDEVDefaultVersionStrategy: DDEVVersionStrategy {
    static let current = DDEVDefaultVersionStrategy()
}
