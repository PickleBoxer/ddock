import AppKit

/// Folders DDock treats as project locations: seeds where a future "create a new DDEV project"
/// feature would create one, and (once the Finder integration lands) the roots its Finder Sync
/// Extension watches for right-click Configure/Info actions. Plain path strings, not bookmark
/// data - App Sandbox is off for this target and staying off (`docs/ddev.md`), so bookmark data's
/// usual benefit (surviving a sandboxed relaunch without re-prompting) doesn't apply here.
/// Deliberately not folded into `OpenInService`, whose own scope is launching external apps, not
/// this.
enum ProjectsPreferences {
    /// Shared between this target and the Finder Sync Extension target once it exists (chunk 3) -
    /// the extension needs to read `projectFolders` too, which a sandboxed extension can't do via
    /// plain `UserDefaults.standard`. No shared framework exists between the two targets, so this
    /// literal will need duplicating there; keep both in sync if it ever changes.
    private static let appGroupID = "group.com.DDock"
    private static let projectFoldersDefaultsKey = "ProjectsPreferences.projectFolders"

    /// Common locations offered as one-click adds in the UI - only ever added on explicit user
    /// action, never silently. Filtered to those that exist on disk and aren't already added.
    static let suggestedFolderPaths: [String] = ["Sites", "Projects", "dev"].map {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: $0).path
    }

    /// One source of truth for the persisted preference. The App Group suite, not `.standard` -
    /// this needs to be readable by the sandboxed Finder Sync Extension too, not just this target.
    static var projectFolders: [String] {
        get { defaults.stringArray(forKey: projectFoldersDefaultsKey) ?? [] }
        set { defaults.set(newValue, forKey: projectFoldersDefaultsKey) }
    }

    /// Force-unwrapped deliberately: a missing App Group suite means the entitlement itself is
    /// missing or misconfigured, a build-time mistake to fail loudly on, not a runtime condition
    /// to recover from.
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID)!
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
