import Foundation

/// The `ddock://finder-action` contract between the `DDockFinderSync` extension and the main app -
/// compiled into both targets so a renamed or added case is a compile error, not a silent no-op.
enum FinderAction: String {
    case config
    case info
    case delete

    private static let scheme = "ddock"
    private static let host = "finder-action"

    /// Built by `DDockFinderSync` to hand an action off to the main app via `NSWorkspace.shared.open(_:)`.
    func url(forProjectAt path: String) -> URL? {
        guard var components = URLComponents(string: "\(Self.scheme)://\(Self.host)") else { return nil }
        components.queryItems = [
            URLQueryItem(name: "type", value: rawValue),
            URLQueryItem(name: "path", value: path)
        ]
        return components.url
    }

    /// Parsed by the main app from a URL forwarded via `application(_:open:)`.
    static func parse(_ url: URL) -> (action: FinderAction, path: String)? {
        guard url.scheme == scheme, url.host == host,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems,
              let typeValue = queryItems.first(where: { $0.name == "type" })?.value,
              let action = FinderAction(rawValue: typeValue),
              let path = queryItems.first(where: { $0.name == "path" })?.value
        else { return nil }
        return (action, path)
    }
}
