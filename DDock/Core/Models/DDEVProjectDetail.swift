import Foundation

/// Decoded from `ddev describe <project> -j`. Carries the full payload, not just what's displayed.
struct DDEVProjectDetail: Sendable, Decodable {
    let name: String
    let type: String
    let status: DDEVStatus
    let statusDescription: String
    let approot: String
    let docroot: String
    let shortroot: String
    let hostname: String
    let hostnames: [String]
    let primaryURL: String?
    let httpURL: String?
    let httpsURL: String?
    let httpURLs: [String]
    let httpsURLs: [String]
    let urls: [String]

    let phpVersion: String?
    let nodejsVersion: String?
    let webserverType: String?
    let webImage: String?
    let performanceMode: String?
    let mutagenEnabled: Bool
    let mutagenStatus: String?
    let xdebugEnabled: Bool

    let databaseType: String?
    let databaseVersion: String?
    let databaseImage: String?
    let databaseInfo: DDEVDatabaseInfo?

    let router: String?
    let routerDisabled: Bool
    let routerStatus: String?
    let routerHTTPPort: String?
    let routerHTTPSPort: String?

    let mailpitURL: String?
    let mailpitHTTPSURL: String?
    let xhguiURL: String?
    let xhguiHTTPSURL: String?
    let xhguiStatus: String?
    let xhprofMode: String?

    let sshAgentStatus: String?
    let failOnHookFail: Bool

    let services: [String: DDEVServiceDetail]

    enum CodingKeys: String, CodingKey {
        case name, type, status, approot, docroot, shortroot, hostname, hostnames, router, urls, services
        case statusDescription = "status_desc"
        case primaryURL = "primary_url"
        case httpURL = "httpurl"
        case httpsURL = "httpsurl"
        case httpURLs = "httpURLs"
        case httpsURLs = "httpsURLs"
        case phpVersion = "php_version"
        case nodejsVersion = "nodejs_version"
        case webserverType = "webserver_type"
        case webImage = "webimg"
        case performanceMode = "performance_mode"
        case mutagenEnabled = "mutagen_enabled"
        case mutagenStatus = "mutagen_status"
        case xdebugEnabled = "xdebug_enabled"
        case databaseType = "database_type"
        case databaseVersion = "database_version"
        case databaseImage = "dbimg"
        case databaseInfo = "dbinfo"
        case routerDisabled = "router_disabled"
        case routerStatus = "router_status"
        case routerHTTPPort = "router_http_port"
        case routerHTTPSPort = "router_https_port"
        case mailpitURL = "mailpit_url"
        case mailpitHTTPSURL = "mailpit_https_url"
        case xhguiURL = "xhgui_url"
        case xhguiHTTPSURL = "xhgui_https_url"
        case xhguiStatus = "xhgui_status"
        case xhprofMode = "xhprof_mode"
        case sshAgentStatus = "ssh_agent_status"
        case failOnHookFail = "fail_on_hook_fail"
    }

    var isRunning: Bool { status == .running }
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

struct DDEVDescribeResponse: Sendable, Decodable {
    let raw: DDEVProjectDetail
}
