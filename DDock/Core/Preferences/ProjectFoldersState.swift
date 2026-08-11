import Observation

/// Mirrors `ProjectFoldersStore.projectFolders` as `@Observable` state.
@Observable
@MainActor
final class ProjectFoldersState {
    private(set) var folders: [String] = ProjectFoldersStore.projectFolders

    func addFolder() {
        ProjectFoldersStore.addFolder()
        folders = ProjectFoldersStore.projectFolders
    }

    func addFolder(path: String) {
        ProjectFoldersStore.addFolder(path: path)
        folders = ProjectFoldersStore.projectFolders
    }

    func removeFolder(path: String) {
        ProjectFoldersStore.removeFolder(path: path)
        folders = ProjectFoldersStore.projectFolders
    }
}
