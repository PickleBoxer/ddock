import Foundation

/// A catalog entry from `ddev add-on list`'s structured `raw` array - snake_case JSON keys,
/// confirmed live (unlike `DDEVInstalledAddon` below, whose Go struct has no `json:` tags).
struct DDEVAddon: Sendable, Decodable, Identifiable {
    enum Kind: String, Sendable, Decodable {
        case official, contrib, unknown

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer().decode(String.self)
            self = Kind(rawValue: value) ?? .unknown
        }
    }

    let title: String
    let user: String
    let repo: String
    let description: String
    let type: Kind
    let dependencies: [String]?

    var id: String { "\(user)/\(repo)" }

    enum CodingKeys: String, CodingKey {
        case title, user, repo, description, type, dependencies
    }
}

struct DDEVAddonListResponse: Sendable, Decodable {
    let raw: [DDEVAddon]
}

/// An installed add-on's manifest from `ddev add-on list --installed`'s structured `raw` payload -
/// PascalCase JSON keys, confirmed live against a real install (the Go struct has no `json:` tags,
/// unlike `DDEVAddon`'s catalog shape above).
struct DDEVInstalledAddon: Sendable, Decodable, Identifiable {
    let name: String
    let repository: String
    let version: String
    let installDate: Date

    /// `repository` (`"owner/repo"` for a catalog install, the raw source string for a manual
    /// URL/tarball install) is `DDEVAddon.id`'s exact join key - see `AddonStore.rows(for:)`.
    var id: String { repository }

    enum CodingKeys: String, CodingKey {
        case name = "Name"
        case repository = "Repository"
        case version = "Version"
        case installDate = "InstallDate"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        repository = try container.decode(String.self, forKey: .repository)
        version = try container.decode(String.self, forKey: .version)
        let rawInstallDate = try container.decode(String.self, forKey: .installDate)
        installDate = try Date(rawInstallDate, strategy: .iso8601)
    }
}

/// `raw` is absent entirely (not an empty array) when a project has zero installed add-ons -
/// confirmed live, the same "legitimate empty state" shape `DDEVSnapshotListResponse` models.
struct DDEVAddonInstalledResponse: Sendable, Decodable {
    let raw: [DDEVInstalledAddon]?
}
