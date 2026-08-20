import Foundation

/// A project's identity and state, accumulated from up to two disjoint `ddev` command waves - the
/// list wave (`ddev list -j`) and the describe wave (`ddev describe <project> -j`) - rather than
/// two separate decoded shapes behind a shared protocol (formerly `DDEVProject`/`DDEVProjectDetail`,
/// see ADR-0010). A field belongs to whichever wave actually reports it, never both: `list -j` and
/// `describe -j`'s raw payloads genuinely overlap on the wire (both report `status`, `primary_url`,
/// `mutagen_enabled`, and more - confirmed live against `arp-kickstart`), but only the wave
/// documented as that field's owner below ever decodes it; the other wave's decoder simply has no
/// corresponding property to fill.
///
/// List-wave fields are always present once a project is known at all; `describeWave` starts `nil`
/// and is filled in by `apply(_:)` once that project's describe wave completes. Every describe-wave
/// field lives on the single nested `describeWave` rather than as 20-odd flat optionals on this
/// type directly - `ProjectStore` (ticket 03) needs to apply/clear/preserve that whole batch as one
/// unit (on describe fetch, on Detail-window eviction, and across a routine list-wave refresh,
/// respectively), which collapses to one assignment each this way.
nonisolated struct DDEVProjectRecord: Identifiable, Sendable {
    var id: String { name }

    // MARK: - List wave (`ddev list -j`)

    let name: String
    let approot: String
    let type: String
    let docroot: String
    let status: DDEVStatus
    let statusDescription: String
    let mutagenEnabled: Bool
    let mutagenStatus: String?
    let router: String?
    let routerDisabled: Bool
    let primaryURL: String?
    let httpURL: String?
    let httpsURL: String?
    let mailpitURL: String?
    let mailpitHTTPSURL: String?
    let xhguiURL: String?
    let xhguiHTTPSURL: String?
    let location: String
    let nodejsVersion: String?

    // MARK: - Describe wave (`ddev describe <project> -j`)

    var describeWave: DescribeFields?

    var isRunning: Bool { status == .running }
}

extension DDEVProjectRecord: Decodable {
    enum CodingKeys: String, CodingKey {
        case name, approot, type, docroot, status, router
        case statusDescription = "status_desc"
        case mutagenEnabled = "mutagen_enabled"
        case mutagenStatus = "mutagen_status"
        case routerDisabled = "router_disabled"
        case primaryURL = "primary_url"
        case httpURL = "httpurl"
        case httpsURL = "httpsurl"
        case mailpitURL = "mailpit_url"
        case mailpitHTTPSURL = "mailpit_https_url"
        case xhguiURL = "xhgui_url"
        case xhguiHTTPSURL = "xhgui_https_url"
        case location = "shortroot"
        case nodejsVersion = "nodejs_version"
    }

    /// Decodes exactly the list wave - `describeWave` starts `nil` until `apply(_:)` runs.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        approot = try container.decode(String.self, forKey: .approot)
        type = try container.decode(String.self, forKey: .type)
        docroot = try container.decode(String.self, forKey: .docroot)
        status = try container.decode(DDEVStatus.self, forKey: .status)
        statusDescription = try container.decode(String.self, forKey: .statusDescription)
        mutagenEnabled = try container.decode(Bool.self, forKey: .mutagenEnabled)
        mutagenStatus = try container.decodeIfPresent(String.self, forKey: .mutagenStatus)
        router = try container.decodeIfPresent(String.self, forKey: .router)
        routerDisabled = try container.decode(Bool.self, forKey: .routerDisabled)
        primaryURL = try container.decodeIfPresent(String.self, forKey: .primaryURL)
        httpURL = try container.decodeIfPresent(String.self, forKey: .httpURL)
        httpsURL = try container.decodeIfPresent(String.self, forKey: .httpsURL)
        mailpitURL = try container.decodeIfPresent(String.self, forKey: .mailpitURL)
        mailpitHTTPSURL = try container.decodeIfPresent(String.self, forKey: .mailpitHTTPSURL)
        xhguiURL = try container.decodeIfPresent(String.self, forKey: .xhguiURL)
        xhguiHTTPSURL = try container.decodeIfPresent(String.self, forKey: .xhguiHTTPSURL)
        location = try container.decode(String.self, forKey: .location)
        nodejsVersion = try container.decodeIfPresent(String.self, forKey: .nodejsVersion)
        describeWave = nil
    }
}

/// `ddev list -j` wraps its payload the same way `describe -j`/`config global -j` do.
struct DDEVProjectRecordListResponse: Sendable, Decodable {
    let raw: [DDEVProjectRecord]
}

extension DDEVProjectRecord {
    /// The describe wave's own fields - everything `describe -j` reports that the list wave
    /// doesn't already own. Decode-only: never constructed except by
    /// `DDEVProjectRecordDescribeResponse`, and consumed only through `apply(_:)`.
    struct DescribeFields: Sendable, Decodable {
        let phpVersion: String?
        let webserverType: String?
        let webImage: String?
        /// Declared/configured value only - the live runtime toggle is tracked separately (`Live
        /// state` in `CONTEXT.md`), since this field has been observed to go stale right after
        /// toggling.
        let xdebugEnabled: Bool
        let databaseType: String?
        let databaseVersion: String?
        let databaseImage: String?
        let databaseInfo: DDEVDatabaseInfo?
        let hostname: String
        let hostnames: [String]
        let httpURLs: [String]
        let httpsURLs: [String]
        let urls: [String]
        let routerStatus: String?
        let routerStatusLog: String?
        /// Effective (merged) ports, unlike any project-level override elsewhere.
        let routerHTTPPort: String?
        let routerHTTPSPort: String?
        let xhguiStatus: String?
        let xhprofMode: String?
        let sshAgentStatus: String?
        let failOnHookFail: Bool
        /// Effective performance mode.
        let performanceMode: String?
        let services: [String: DDEVServiceDetail]

        enum CodingKeys: String, CodingKey {
            case hostname, hostnames, urls, services
            case phpVersion = "php_version"
            case webserverType = "webserver_type"
            case webImage = "webimg"
            case xdebugEnabled = "xdebug_enabled"
            case databaseType = "database_type"
            case databaseVersion = "database_version"
            case databaseImage = "dbimg"
            case databaseInfo = "dbinfo"
            case httpURLs = "httpURLs"
            case httpsURLs = "httpsURLs"
            case routerStatus = "router_status"
            case routerStatusLog = "router_status_log"
            case routerHTTPPort = "router_http_port"
            case routerHTTPSPort = "router_https_port"
            case xhguiStatus = "xhgui_status"
            case xhprofMode = "xhprof_mode"
            case sshAgentStatus = "ssh_agent_status"
            case failOnHookFail = "fail_on_hook_fail"
            case performanceMode = "performance_mode"
        }
    }

    /// Fills in the describe wave from a completed fetch - list-wave fields are left untouched.
    mutating func apply(_ fields: DescribeFields) {
        describeWave = fields
    }
}

/// `ddev describe -j` wraps its payload the same way `list -j` does.
struct DDEVProjectRecordDescribeResponse: Sendable, Decodable {
    let raw: DDEVProjectRecord.DescribeFields
}

/// The three-state result of a `ddev list -j`/`describe -j` `status` field.
nonisolated enum DDEVStatus: String, Sendable, Decodable {
    case running, paused, stopped, starting, stopping
    case unknown

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = DDEVStatus(rawValue: value) ?? .unknown
    }
}

struct DDEVDatabaseInfo: Sendable, Decodable {
    let databaseType: String
    let databaseVersion: String
    let host: String
    let port: String
    let publishedPort: Int
    let username: String
    let password: String
    let databaseName: String

    enum CodingKeys: String, CodingKey {
        case databaseType = "database_type"
        case databaseVersion = "database_version"
        case host, username, password
        case port = "dbPort"
        case publishedPort = "published_port"
        case databaseName = "dbname"
    }
}

/// One Docker container backing the project. `status` is a raw Docker state string, not `DDEVStatus`.
struct DDEVServiceDetail: Sendable, Decodable {
    let shortName: String
    let fullName: String
    let image: String
    let status: String
    let exposedPorts: String
    let hostPorts: String
    let httpURL: String?
    let httpsURL: String?
    let virtualHost: String?
    let describeInfo: String?
    let describeURLPort: String?

    enum CodingKeys: String, CodingKey {
        case image, status
        case shortName = "short_name"
        case fullName = "full_name"
        case exposedPorts = "exposed_ports"
        case hostPorts = "host_ports"
        case httpURL = "http_url"
        case httpsURL = "https_url"
        case virtualHost = "virtual_host"
        case describeInfo = "describe-info"
        case describeURLPort = "describe-url-port"
    }

    var isRunning: Bool { status.lowercased() == "running" }
}
