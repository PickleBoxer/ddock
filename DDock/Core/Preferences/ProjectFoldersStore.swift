import AppKit

/// Folders DDock treats as project locations, watched by the Finder Sync Extension.
enum ProjectFoldersStore {
    static let suggestedFolderPaths: [String] = ["Sites", "Projects", "dev"].map {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: $0).path
    }

    /// Posts a Darwin notification on change so `FinderSync.swift` can live-update.
    static var projectFolders: [String] {
        get { defaults.stringArray(forKey: AppGroup.projectFoldersDefaultsKey) ?? [] }
        set {
            defaults.set(newValue, forKey: AppGroup.projectFoldersDefaultsKey)
            CFNotificationCenterPostNotification(
                CFNotificationCenterGetDarwinNotifyCenter(),
                CFNotificationName(AppGroup.projectFoldersChangedNotification as CFString),
                nil, nil, true
            )
        }
    }

    /// A missing App Group suite means the entitlement is misconfigured - fail loudly.
    private static var defaults: UserDefaults {
        UserDefaults(suiteName: AppGroup.id)!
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
