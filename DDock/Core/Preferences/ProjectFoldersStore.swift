import AppKit

/// Folders DDock treats as project locations, watched by the Finder Sync Extension.
enum ProjectFoldersStore {
    /// Duplicated in `DDockFinderSync` - no shared framework between the two targets.
    private static let appGroupID = "group.com.DDock"
    /// Kept as its pre-rename literal - changing it would drop existing installs' folders.
    private static let projectFoldersDefaultsKey = "ProjectsPreferences.projectFolders"
    private static let projectFoldersChangedNotification = "com.DDock.projectFoldersChanged"

    static let suggestedFolderPaths: [String] = ["Sites", "Projects", "dev"].map {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: $0).path
    }

    /// Posts a Darwin notification on change so `FinderSync.swift` can live-update.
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

    /// A missing App Group suite means the entitlement is misconfigured - fail loudly.
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID)!
    }

    static var availableSuggestions: [String] {
        let existing = Set(projectFolders)
        return suggestedFolderPaths.filter { !existing.contains($0) && FileManager.default.fileExists(atPath: $0) }
    }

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
