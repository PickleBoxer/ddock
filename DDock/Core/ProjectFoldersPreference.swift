import Observation

/// Mirrors `ProjectsPreferences.projectFolders` as `@Observable` state, resyncing after every
/// mutation - `SettingsView` and `OnboardingWizardView` each hand-rolled the
/// mutate-then-manually-resync pattern before this existed.
@Observable
@MainActor
final class ProjectFoldersPreference {
    private(set) var folders: [String] = ProjectsPreferences.projectFolders

    func addFolder() {
        ProjectsPreferences.addFolder()
        folders = ProjectsPreferences.projectFolders
    }

    func addFolder(path: String) {
        ProjectsPreferences.addFolder(path: path)
        folders = ProjectsPreferences.projectFolders
    }

    func removeFolder(path: String) {
        ProjectsPreferences.removeFolder(path: path)
        folders = ProjectsPreferences.projectFolders
    }
}
