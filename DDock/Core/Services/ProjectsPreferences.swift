import AppKit

/// Where a future "create a new DDEV project" feature would create it - not built, not scoped
/// yet (see `.scratch/app-startup/issues/08-default-projects-folder-preference.md`). Stored now,
/// inert, with no consumer today. Plain path string, not bookmark data - App Sandbox is off and
/// staying off (`docs/ddev.md`), so bookmark data's usual benefit (surviving a sandboxed relaunch
/// without re-prompting) doesn't apply. Deliberately not folded into `OpenInService`, whose own
/// scope is launching external apps, not this.
enum ProjectsPreferences {
    private static let defaultFolderDefaultsKey = "ProjectsPreferences.defaultFolderPath"

    /// One source of truth for the persisted preference.
    static var defaultFolderPath: String? {
        get { UserDefaults.standard.string(forKey: defaultFolderDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: defaultFolderDefaultsKey) }
    }

    /// Presents a folder-only `NSOpenPanel` - the native macOS way, not `.fileImporter` - and
    /// persists the chosen path unless the user cancels.
    @MainActor
    static func chooseDefaultFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        defaultFolderPath = url.path
    }
}
