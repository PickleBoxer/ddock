import Foundation

// `nonisolated`: without it, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` implicitly isolates this
// type to the main actor even though it conforms to `Sendable` - isolation and Sendable are
// separate axes, and an isolated type's `KeyPath`s can't be proven `Sendable` (needed for
// `Table`'s `sortOrder`/`KeyPathComparator`, see docs/list.md).
nonisolated struct DDEVProject: Identifiable, Sendable, Decodable {
    var id: String { name }

    let name: String
    let status: DDEVStatus
    let location: String
    let approot: String
    let primaryURL: String?
    let type: String

    enum CodingKeys: String, CodingKey {
        case name, status, type, approot
        case location = "shortroot"
        case primaryURL = "primary_url"
    }

    var isRunning: Bool { status == .running }
}

nonisolated enum DDEVStatus: String, Sendable, Decodable {
    case running, paused, stopped, starting, stopping
    case unknown

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = DDEVStatus(rawValue: value) ?? .unknown
    }
}

/// `ddev list -j` wraps the project array in a JSON-logging envelope; only `raw` is used.
struct DDEVListResponse: Sendable, Decodable {
    let raw: [DDEVProject]
}
