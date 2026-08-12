import Foundation

/// Decoded from `ddev snapshot --list -j`'s structured `raw` payload.
struct DDEVSnapshot: Sendable, Decodable, Identifiable {
    let name: String
    let created: Date

    var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name = "Name"
        case created = "Created"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        let rawCreated = try container.decode(String.self, forKey: .created)
        // Plain `.iso8601` (not `.time(includingFractionalSeconds: true)`) - the fractional-seconds
        // variant silently drops the timezone offset on this toolchain, confirmed live against
        // ddev's actual nanosecond-precision timestamps; plain `.iso8601` tolerates the extra
        // fractional digits and applies the offset correctly.
        created = try Date(rawCreated, strategy: .iso8601)
    }
}

/// `raw` is keyed by project name; a project with no snapshots yet decodes to `nil` rather than `[]`.
struct DDEVSnapshotListResponse: Sendable, Decodable {
    let raw: [String: [DDEVSnapshot]?]
}
