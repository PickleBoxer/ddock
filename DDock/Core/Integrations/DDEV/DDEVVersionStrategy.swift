import Foundation

/// Isolates whatever could differ between DDEV releases behind one conformance per supported
/// version: which command arguments `DDEV.swift` constructs, and how to interpret `config.yaml`'s
/// schema for the Project Config page's file-sourced fields (ticket 07). Exactly one conformance
/// exists today, covering the currently-documented DDEV version (confirmed live against v1.25.2) -
/// a future release changing either surface becomes a new conformance rather than edits scattered
/// through existing decode/command code (ADR-0012). Falling outside every known conformance's
/// version range isn't a distinct failure mode - callers pick this one regardless, and any real
/// divergence surfaces as an ordinary decode/command failure later.
protocol DDEVVersionStrategy: Sendable {
    /// Parses `.ddev/config.yaml`'s file-sourced fields for the Project Config page (ADR-0010's
    /// one narrow file-read exception, now covering the full file-sourced set) - never throws, a
    /// missing key or unreadable file just means "unset."
    func parseProjectConfigFile(_ contents: String) -> DDEVProjectConfigFileFields

    /// Formats a Project Config list field's edited values into the single string `ddev config`
    /// expects for that flag - confirmed live (v1.25.2) that comma-joining works uniformly for
    /// every list-valued flag this page writes (`additional-hostnames`/`additional-fqdns`/
    /// `web-environment`/`upload-dirs`).
    func joinedConfigValue(_ values: [String]) -> String
}

/// The one strategy conformance that exists today, covering the currently-documented DDEV version.
struct DDEVDefaultVersionStrategy: DDEVVersionStrategy {
    static let current = DDEVDefaultVersionStrategy()

    func joinedConfigValue(_ values: [String]) -> String {
        values.joined(separator: ",")
    }

    func parseProjectConfigFile(_ contents: String) -> DDEVProjectConfigFileFields {
        let lines = contents.split(separator: "\n", omittingEmptySubsequences: false)
        var fields = DDEVProjectConfigFileFields()
        fields.additionalHostnames = Self.list("additional_hostnames", in: lines)
        fields.additionalFQDNs = Self.list("additional_fqdns", in: lines)
        fields.useDNSWhenPossible = Self.scalar("use_dns_when_possible", in: lines).map { $0 != "false" } ?? true
        fields.composerVersion = Self.scalar("composer_version", in: lines) ?? ""
        fields.composerRoot = Self.scalar("composer_root", in: lines) ?? ""
        fields.corepackEnable = Self.scalar("corepack_enable", in: lines) == "true"
        fields.webEnvironment = Self.list("web_environment", in: lines)
        fields.uploadDirs = Self.list("upload_dirs", in: lines)
        fields.shareDefaultProvider = Self.scalar("share_default_provider", in: lines) ?? ""
        return fields
    }

    /// A minimal top-level `key: value` reader for `.ddev/config.yaml`'s known, flat shape - not a
    /// general YAML parser. Confirmed live (v1.25.2) that `ddev config` always writes a scalar on
    /// the same line as its key; a commented-out example line (`# key: value`) never matches, since
    /// it doesn't start with the bare key. Returns `nil` for an absent key or an empty/`[]` value.
    private static func scalar(_ key: String, in lines: [Substring]) -> String? {
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("\(key):") else { continue }
            let value = trimmed.dropFirst("\(key):".count).trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty, value != "[]" else { return nil }
            return unquoted(value)
        }
        return nil
    }

    /// A list is either `key: []` (empty) or one `- item` line per entry, indented under a bare
    /// `key:` line - confirmed live (v1.25.2) that `ddev config` writes every non-empty list this
    /// way, never as a flow-style `[a, b]`.
    private static func list(_ key: String, in lines: [Substring]) -> [String] {
        guard let keyLineIndex = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\(key):") }) else {
            return []
        }
        let afterKey = lines[keyLineIndex].trimmingCharacters(in: .whitespaces).dropFirst("\(key):".count)
            .trimmingCharacters(in: .whitespaces)
        guard afterKey.isEmpty else { return [] }

        var values: [String] = []
        for line in lines[(keyLineIndex + 1)...] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("- ") else { break }
            values.append(unquoted(trimmed.dropFirst(2)))
        }
        return values
    }

    private static func unquoted(_ value: some StringProtocol) -> String {
        guard value.count >= 2,
              let first = value.first, let last = value.last,
              (first == "\"" && last == "\"") || (first == "'" && last == "'")
        else { return String(value) }
        return String(value.dropFirst().dropLast())
    }
}

/// Resolves the strategy for a given DDEV version (ADR-0012) - exactly one conformance exists
/// today, so every version (including `.unknown`) resolves to it.
enum DDEVVersionStrategyResolver {
    static func strategy(for version: DDEVVersion) -> any DDEVVersionStrategy {
        DDEVDefaultVersionStrategy.current
    }
}
