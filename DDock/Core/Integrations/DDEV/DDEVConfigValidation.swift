import Foundation

/// Format/range validators for the Global and Project Config fields that stay free text because no
/// enumerable value set exists for them (ADR-0014) - hostnames, FQDNs, environment entries, ports,
/// the project TLD, and the project-root boundary check for path-valued fields.
enum DDEVConfigValidation {
    static let validPortRange = 1...65535

    static func isValidPort(_ text: String) -> Bool {
        guard let port = Int(text) else { return false }
        return validPortRange.contains(port)
    }

    /// A bare hostname, or one with a single leading wildcard label (`*.thirdname`) - DDEV's own
    /// documented `additional_hostnames` shape.
    static func isValidHostname(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let candidate = text.hasPrefix("*.") ? String(text.dropFirst(2)) : text
        guard !candidate.isEmpty else { return false }
        return candidate.range(of: #"^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$"#, options: .regularExpression) != nil
    }

    /// A fully-qualified domain name - at least one dot, same label rules as a hostname.
    static func isValidFQDN(_ text: String) -> Bool {
        isValidHostname(text) && text.contains(".")
    }

    /// `KEY=VALUE` - `KEY` must be a valid environment-variable name; `VALUE` may be anything,
    /// including empty.
    static func isValidEnvironmentEntry(_ text: String) -> Bool {
        guard let separatorIndex = text.firstIndex(of: "=") else { return false }
        let key = text[text.startIndex..<separatorIndex]
        return key.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil
    }

    /// DDEV's `project_tld` - a bare domain-like label, not necessarily dotted (e.g. `"ddev.site"`,
    /// `"test"`, `"docker"`).
    static func isValidTLD(_ text: String) -> Bool {
        !text.isEmpty && isValidHostname(text)
    }

    /// The project-root boundary policy (ADR-0014, "Project-root boundary" in `CONTEXT.md`): every
    /// path-valued Project Config field's picker result must resolve inside the project root.
    static func isDescendant(_ candidatePath: String, ofDirectory rootPath: String) -> Bool {
        relativePath(candidatePath, from: rootPath) != nil
    }

    /// The path `ddev config`'s path-valued flags (`docroot`, `composer-root`, `upload-dirs`)
    /// expect - relative to the project root, `""` for the root itself - or `nil` if `candidatePath`
    /// isn't inside `rootPath` at all.
    static func relativePath(_ candidatePath: String, from rootPath: String) -> String? {
        let candidate = URL(fileURLWithPath: candidatePath).standardizedFileURL.path
        let root = URL(fileURLWithPath: rootPath).standardizedFileURL.path
        guard candidate == root || candidate.hasPrefix(root.hasSuffix("/") ? root : root + "/") else { return nil }
        guard candidate != root else { return "" }
        return String(candidate.dropFirst(root.count + (root.hasSuffix("/") ? 0 : 1)))
    }
}
