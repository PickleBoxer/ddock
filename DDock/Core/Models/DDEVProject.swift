import Foundation

/// The identity fields `ddev list` and `ddev describe` both report, so a view can render from
/// whichever one it has - `DDEVProject` (fast, list-wide) or `DDEVProjectDetail` (slow, per-project).
/// `nonisolated`: `DDEVProject` conforms to this and is itself `nonisolated` for `Table`'s
/// `sortOrder` KeyPaths - an isolated protocol requirement would poison their Sendability.
nonisolated protocol DDEVProjectSummary {
    var name: String { get }
    var type: String { get }
    var approot: String { get }
    var primaryURL: String? { get }
    var status: DDEVStatus { get }
}

nonisolated extension DDEVProjectSummary {
    var isRunning: Bool { status == .running }
}

// `nonisolated`: an actor-isolated type's `KeyPath`s can't be proven `Sendable`, needed for
// `Table`'s `sortOrder`.
nonisolated struct DDEVProject: Identifiable, Sendable, Decodable, DDEVProjectSummary {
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
}

nonisolated enum DDEVStatus: String, Sendable, Decodable {
    case running, paused, stopped, starting, stopping
    case unknown

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = DDEVStatus(rawValue: value) ?? .unknown
    }
}

struct DDEVListResponse: Sendable, Decodable {
    let raw: [DDEVProject]
}
