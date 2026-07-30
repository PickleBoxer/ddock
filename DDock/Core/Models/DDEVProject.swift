import Foundation

struct DDEVProject: Identifiable, Sendable, Decodable {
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

enum DDEVStatus: String, Sendable, Decodable {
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
