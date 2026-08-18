import Foundation

/// The curated subset of `ddev config global -j`'s output Settings exposes - not a full mirror.
/// Every value comes back as a string from `ddev` itself (even booleans/ports), so the raw fields
/// stay `String` and the `Bool`-typed fields get a computed accessor rather than a custom decode.
nonisolated struct DDEVGlobalConfig: Sendable, Decodable {
    let performanceMode: String
    let routerHTTPPort: String
    let routerHTTPSPort: String
    let mailpitHTTPPort: String
    let mailpitHTTPSPort: String
    let instrumentationOptIn: String
    let projectTLD: String
    let routerBindAllInterfaces: String
    let useHardenedImages: String
    let shareDefaultProvider: String

    enum CodingKeys: String, CodingKey {
        case performanceMode = "performance-mode"
        case routerHTTPPort = "router-http-port"
        case routerHTTPSPort = "router-https-port"
        case mailpitHTTPPort = "mailpit-http-port"
        case mailpitHTTPSPort = "mailpit-https-port"
        case instrumentationOptIn = "instrumentation-opt-in"
        case projectTLD = "project-tld"
        case routerBindAllInterfaces = "router-bind-all-interfaces"
        case useHardenedImages = "use-hardened-images"
        case shareDefaultProvider = "share-default-provider"
    }

    var instrumentationOptInEnabled: Bool { instrumentationOptIn == "true" }
    var routerBindAllInterfacesEnabled: Bool { routerBindAllInterfaces == "true" }
    var useHardenedImagesEnabled: Bool { useHardenedImages == "true" }
}

/// `ddev config global -j` wraps its payload the same way `list -j`/`describe -j` do.
struct DDEVGlobalConfigResponse: Sendable, Decodable {
    let raw: DDEVGlobalConfig
}
