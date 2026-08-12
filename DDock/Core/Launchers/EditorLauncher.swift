import AppKit

/// Launches a project's `approot` in the user's chosen code editor.
enum EditorLauncher {
    /// Cursor's bundle ID is tied to a discontinued build tool (ToDesktop) and may change.
    static let apps = SelectableExternalApp(
        knownApps: [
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

    static func open(path: String) throws(LaunchError) {
        guard let bundleID = selectedEditorBundleID else { throw .noDefaultEditor }
        guard let editorURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            let name = apps.name(forBundleID: bundleID) ?? "The selected editor"
            throw .editorNotFound(name: name)
        }
        NSWorkspace.shared.open(
            [URL(fileURLWithPath: path)],
            withApplicationAt: editorURL,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }
}
