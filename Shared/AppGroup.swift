import Foundation

/// The App Group contract between `DDockFinderSync` and the main app's `ProjectFoldersStore` -
/// compiled into both targets, mirroring `FinderAction`'s `Shared/` treatment for the same reason:
/// a renamed or drifted constant here is a compile error, not a silent no-op.
enum AppGroup {
    static let id = "group.com.DDock"
    /// Kept as its pre-rename literal - changing it would drop existing installs' folders.
    static let projectFoldersDefaultsKey = "ProjectsPreferences.projectFolders"
    static let projectFoldersChangedNotification = "com.DDock.projectFoldersChanged"
}
