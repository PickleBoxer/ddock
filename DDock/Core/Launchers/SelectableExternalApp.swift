import AppKit
import UniformTypeIdentifiers

/// A third-party app identified by bundle identifier - the shape shared by `TerminalLauncher`'s and
/// `EditorLauncher`'s known-app lists.
struct KnownApp: Identifiable, Sendable, Hashable, Codable {
    let bundleIdentifier: String
    let name: String
    var id: String { bundleIdentifier }
}

/// Filters a known-app list down to what's installed, persists the user's choice among them under
/// one `UserDefaults` key, and lets the user extend the list with an app of their own choosing - the
/// scaffolding `TerminalLauncher` and `EditorLauncher` both need, independent of what each one does
/// once a choice resolves to a URL.
struct SelectableExternalApp {
    /// Curated apps offered up front.
    let knownApps: [KnownApp]
    private let defaultsKey: String

    init(knownApps: [KnownApp], defaultsKey: String) {
        self.knownApps = knownApps
        self.defaultsKey = defaultsKey
    }

    /// Apps the user added themselves via ``chooseCustomApp()``, on top of `knownApps`.
    var customApps: [KnownApp] {
        get {
            guard let data = UserDefaults.standard.data(forKey: customAppsDefaultsKey) else { return [] }
            return (try? JSONDecoder().decode([KnownApp].self, from: data)) ?? []
        }
        nonmutating set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: customAppsDefaultsKey)
        }
    }

    var installedApps: [KnownApp] {
        (knownApps + customApps).filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleIdentifier) != nil }
    }

    /// `nil` means unset - each caller decides what that means (auto-detect, or "no default set").
    var selectedBundleID: String? {
        get { UserDefaults.standard.string(forKey: defaultsKey) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    func name(forBundleID bundleID: String) -> String? {
        (knownApps + customApps).first { $0.bundleIdentifier == bundleID }?.name
    }

    func isKnown(bundleIdentifier: String) -> Bool {
        knownApps.contains { $0.bundleIdentifier == bundleIdentifier }
    }

    /// Lets the user pick an arbitrary `.app` via Finder - for an editor DDock doesn't curate by
    /// default - and adds it to ``customApps``. Returns `nil` if the user cancels, or if the picked
    /// bundle has no identifier to persist.
    @MainActor
    func chooseCustomApp() -> KnownApp? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"

        guard panel.runModal() == .OK, let url = panel.urls.first,
              let bundleIdentifier = Bundle(url: url)?.bundleIdentifier
        else { return nil }

        let name = FileManager.default.displayName(atPath: url.path).replacing(".app", with: "")
        let app = KnownApp(bundleIdentifier: bundleIdentifier, name: name)

        if !isKnown(bundleIdentifier: bundleIdentifier) && !customApps.contains(app) {
            customApps.append(app)
        }
        return app
    }

    private var customAppsDefaultsKey: String { "\(defaultsKey).customApps" }
}
