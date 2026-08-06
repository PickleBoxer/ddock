import AppKit

/// Folders DDock treats as project locations: seeds where a future "create a new DDEV project"
/// feature would create one, and (once the Finder integration lands) the roots its Finder Sync
/// Extension watches for right-click Configure/Info actions. Plain path strings, not bookmark
/// data - App Sandbox is off for this target and staying off (`docs/ddev.md`), so bookmark data's
/// usual benefit (surviving a sandboxed relaunch without re-prompting) doesn't apply here.
/// Deliberately not folded into `OpenInService`, whose own scope is launching external apps, not
/// this.
enum ProjectsPreferences {
    private static let projectFoldersDefaultsKey = "ProjectsPreferences.projectFolders"

    /// Common locations offered as one-click adds in the UI - only ever added on explicit user
    /// action, never silently. Filtered to those that exist on disk and aren't already added.
    static let suggestedFolderPaths: [String] = ["Sites", "Projects", "dev"].map {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: $0).path
    }

    /// One source of truth for the persisted preference.
    static var projectFolders: [String] {
        get { UserDefaults.standard.stringArray(forKey: projectFoldersDefaultsKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: projectFoldersDefaultsKey) }
    }

    static var availableSuggestions: [String] {
        let existing = Set(projectFolders)
        return suggestedFolderPaths.filter { !existing.contains($0) && FileManager.default.fileExists(atPath: $0) }
    }

    /// Presents a folder-only `NSOpenPanel` - the native macOS way, not `.fileImporter` - and
    /// appends any newly chosen paths not already in the list.
    @MainActor
    static func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"

        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            addFolder(path: url.path)
        }
    }

    static func addFolder(path: String) {
        guard !projectFolders.contains(path) else { return }
        projectFolders.append(path)
    }

    static func removeFolder(path: String) {
        projectFolders.removeAll { $0 == path }
    }
}
