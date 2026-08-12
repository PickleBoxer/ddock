import AppKit

/// A third-party app identified by bundle identifier - the shape shared by `TerminalLauncher`'s and
/// `EditorLauncher`'s known-app lists.
struct KnownApp: Identifiable, Sendable, Hashable {
    let bundleIdentifier: String
    let name: String
    var id: String { bundleIdentifier }
}

/// Filters a known-app list down to what's installed, and persists the user's choice among them
/// under one `UserDefaults` key - the scaffolding `TerminalLauncher` and `EditorLauncher` both need,
/// independent of what each one does once a choice resolves to a URL.
struct SelectableExternalApp {
    let knownApps: [KnownApp]
    private let defaultsKey: String

    init(knownApps: [KnownApp], defaultsKey: String) {
        self.knownApps = knownApps
        self.defaultsKey = defaultsKey
    }

    var installedApps: [KnownApp] {
        knownApps.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleIdentifier) != nil }
    }

    /// `nil` means unset - each caller decides what that means (auto-detect, or "no default set").
    var selectedBundleID: String? {
        get { UserDefaults.standard.string(forKey: defaultsKey) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    func name(forBundleID bundleID: String) -> String? {
        knownApps.first { $0.bundleIdentifier == bundleID }?.name
    }

    func isKnown(bundleIdentifier: String) -> Bool {
        knownApps.contains { $0.bundleIdentifier == bundleIdentifier }
    }
}
