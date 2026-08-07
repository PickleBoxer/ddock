import AppKit

/// Folders DDock treats as project locations - a future "create project" feature's seeds, and
/// the roots the Finder Sync Extension watches. Plain paths, not bookmark data (App Sandbox is
/// off for this target).
enum ProjectsPreferences {
    /// Shared with the `DDockFinderSync` extension - duplicated there too, since no shared
    /// framework exists between the two targets.
    private static let appGroupID = "group.com.DDock"
    private static let projectFoldersDefaultsKey = "ProjectsPreferences.projectFolders"
    private static let projectFoldersChangedNotification = "com.DDock.projectFoldersChanged"

    /// Common locations offered as one-click adds - only added on explicit user action.
    static let suggestedFolderPaths: [String] = ["Sites", "Projects", "dev"].map {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: $0).path
    }

    /// The App Group suite, not `.standard` - readable by the sandboxed extension too. Posts a
    /// Darwin notification on change so `FinderSync.swift` can live-update its watched folders.
    static var projectFolders: [String] {
        get { defaults.stringArray(forKey: projectFoldersDefaultsKey) ?? [] }
        set {
            defaults.set(newValue, forKey: projectFoldersDefaultsKey)
            CFNotificationCenterPostNotification(
                CFNotificationCenterGetDarwinNotifyCenter(),
                CFNotificationName(projectFoldersChangedNotification as CFString),
                nil, nil, true
            )
        }
    }

    /// Force-unwrapped: a missing App Group suite means the entitlement is misconfigured, a
    /// build-time mistake to fail loudly on.
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID)!
    }

    static var availableSuggestions: [String] {
        let existing = Set(projectFolders)
        return suggestedFolderPaths.filter { !existing.contains($0) && FileManager.default.fileExists(atPath: $0) }
    }

    /// Presents a folder-only `NSOpenPanel` and appends any newly chosen paths.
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
