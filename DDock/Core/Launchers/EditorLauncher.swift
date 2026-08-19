import AppKit

/// Launches a project's `approot` in the user's chosen code editor.
enum EditorLauncher {
    /// PhpStorm leads the list - DDEV's own projects are mostly PHP. Cursor's bundle ID is tied to a
    /// discontinued build tool (ToDesktop) and may change.
    static let apps = SelectableExternalApp(
        knownApps: [
            KnownApp(bundleIdentifier: "com.jetbrains.PhpStorm", name: "PhpStorm"),
            KnownApp(bundleIdentifier: "com.microsoft.VSCode", name: "Visual Studio Code"),
            KnownApp(bundleIdentifier: "com.microsoft.VSCodeInsiders", name: "Visual Studio Code Insiders"),
            KnownApp(bundleIdentifier: "com.todesktop.230313mzl4w4u92", name: "Cursor"),
            KnownApp(bundleIdentifier: "com.sublimetext.4", name: "Sublime Text"),
            KnownApp(bundleIdentifier: "dev.zed.Zed", name: "Zed"),
            KnownApp(bundleIdentifier: "dev.zed.Zed-Preview", name: "Zed Preview"),
            KnownApp(bundleIdentifier: "dev.zed.Zed-Nightly", name: "Zed Nightly"),
            KnownApp(bundleIdentifier: "com.apple.dt.Xcode", name: "Xcode"),
            KnownApp(bundleIdentifier: "com.barebones.bbedit", name: "BBEdit"),
            KnownApp(bundleIdentifier: "com.macromates.TextMate", name: "TextMate"),
            KnownApp(bundleIdentifier: "com.panic.Nova", name: "Nova")
        ],
        // Key kept as `OpenInService.*` - renaming the type shouldn't reset a user's saved choice.
        defaultsKey: "OpenInService.selectedEditorBundleID"
    )

    static var installedEditors: [KnownApp] { apps.installedApps }

    static var selectedEditorBundleID: String? {
        get { apps.selectedBundleID }
        set { apps.selectedBundleID = newValue }
    }

    /// Lets the user add an editor DDock doesn't curate by default (e.g. a JetBrains Toolbox shim).
    @MainActor
    static func chooseCustomEditor() -> KnownApp? {
        apps.chooseCustomApp()
    }

    static func open(path: String, appOpener: AppOpening = LiveAppOpener()) async throws(LaunchError) {
        guard let bundleID = selectedEditorBundleID else { throw .noDefaultEditor }
        guard let editorURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            let name = apps.name(forBundleID: bundleID) ?? "The selected editor"
            throw .editorNotFound(name: name)
        }
        do {
            try await appOpener.open(
                [URL(fileURLWithPath: path)],
                withApplicationAt: editorURL,
                configuration: NSWorkspace.OpenConfiguration()
            )
        } catch {
            throw .editorLaunchFailed(underlying: error)
        }
    }
}
