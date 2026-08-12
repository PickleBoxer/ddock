import Foundation

/// `ProjectStore`'s list-loading slice: the project list, its load state, and how to refresh it.
/// Callers that only render or refresh the list depend on this, not the whole store.
@MainActor
protocol ProjectListing: AnyObject {
    var projects: [DDEVProject] { get }
    var isLoading: Bool { get }
    var error: DDEVError? { get }
    var isRefreshing: Bool { get }
    func fetchProjects() async
}

/// `ProjectStore`'s per-project detail-cache slice.
@MainActor
protocol ProjectDetailCaching: AnyObject {
    func detail(for id: DDEVProject.ID) -> DDEVProjectDetail?
    func isLoadingDetail(for id: DDEVProject.ID) -> Bool
    func detailError(for id: DDEVProject.ID) -> DDEVError?
    func isRefreshingDetail(for id: DDEVProject.ID) -> Bool
    func fetchDetail(for id: DDEVProject.ID) async
    func evictDetail(for id: DDEVProject.ID)
}

/// `ProjectStore`'s lifecycle-orchestration slice: start/stop/restart, their shared pending/error
/// tracking, and handing off to a project's GUI client.
@MainActor
protocol ProjectLifecycleControlling: AnyObject {
    var operationTracker: OperationTracker<DDEVProject.ID> { get }
    func start(for id: DDEVProject.ID) async
    func stop(for id: DDEVProject.ID) async
    func restart(for id: DDEVProject.ID) async
    func launchGUIClient(_ command: String, at approot: String) async
}

/// `ProjectStore`'s database-management slice: a project's snapshot list, plus the fallible
/// create/restore/delete/export/import/diagnostics actions. Kept separate from
/// `ProjectDetailCaching` since it's a materially larger, more fallible surface with its own
/// per-action pending/error tracking (`databaseOperationTracker`), not just a single cached value.
@MainActor
protocol DatabaseManaging: AnyObject {
    var databaseOperationTracker: OperationTracker<DatabaseOperationID> { get }
    func snapshots(for id: DDEVProject.ID) -> [DDEVSnapshot]
    func isLoadingSnapshots(for id: DDEVProject.ID) -> Bool
    func snapshotsError(for id: DDEVProject.ID) -> DDEVError?
    func fetchSnapshots(for id: DDEVProject.ID) async
    func diagnosticsMessage(for id: DDEVProject.ID, kind: DatabaseOperationID.Kind) -> String?

    func createSnapshot(for id: DDEVProject.ID, name: String?) async
    func restoreSnapshot(for id: DDEVProject.ID, approot: String, name: String) async
    func deleteSnapshot(for id: DDEVProject.ID, name: String) async
    func exportDatabase(for id: DDEVProject.ID, to destination: URL, compression: DDEV.ExportCompression) async
    func importDatabase(for id: DDEVProject.ID, from source: URL) async
    func importFiles(for id: DDEVProject.ID, approot: String, from source: URL) async
    func checkDatabaseMatch(for id: DDEVProject.ID, approot: String) async
    func volumeDatabaseVersion(for id: DDEVProject.ID, approot: String) async
}

extension ProjectStore: ProjectListing, ProjectDetailCaching, ProjectLifecycleControlling, DatabaseManaging {}
