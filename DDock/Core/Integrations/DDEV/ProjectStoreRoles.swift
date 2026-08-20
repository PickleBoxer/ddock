import Foundation

/// `ProjectStore`'s list-loading slice: the project list, its load state, and how to refresh it.
/// Callers that only render or refresh the list depend on this, not the whole store.
@MainActor
protocol ProjectListing: AnyObject {
    var projects: [DDEVProjectRecord] { get }
    var isLoading: Bool { get }
    var error: DDEVError? { get }
    var isRefreshing: Bool { get }
    func fetchProjects() async
}

/// `ProjectStore`'s per-project detail-cache slice.
@MainActor
protocol ProjectDetailCaching: AnyObject {
    func detail(for id: DDEVProjectRecord.ID) -> DDEVProjectRecord?
    func isLoadingDetail(for id: DDEVProjectRecord.ID) -> Bool
    func detailError(for id: DDEVProjectRecord.ID) -> DDEVError?
    func isRefreshingDetail(for id: DDEVProjectRecord.ID) -> Bool
    func fetchDetail(for id: DDEVProjectRecord.ID) async
    /// Evicts every window-scoped cache for `id` (detail, snapshots, share-default-provider).
    /// Deliberately excludes the maintenance slice's `xdebugStatusLoadables` - it's also fed by
    /// the persistent List row's Debug menu, so evicting it here would blank that row's Xdebug
    /// state while the app keeps running.
    func evict(for id: DDEVProjectRecord.ID)
}

/// `ProjectStore`'s lifecycle-orchestration slice: start/stop/restart, their shared pending/error
/// tracking, and handing off to a project's GUI client.
@MainActor
protocol ProjectLifecycleControlling: AnyObject {
    var operationTracker: OperationTracker<DDEVProjectRecord.ID> { get }
    func start(for id: DDEVProjectRecord.ID) async
    func stop(for id: DDEVProjectRecord.ID) async
    func restart(for id: DDEVProjectRecord.ID) async
    func launchGUIClient(_ command: String, at approot: String) async
}

/// `ProjectStore`'s database-management slice: a project's snapshot list, plus the fallible
/// create/restore/delete/export/import/diagnostics actions. Kept separate from
/// `ProjectDetailCaching` since it's a materially larger, more fallible surface with its own
/// per-action pending/error tracking (`databaseOperationTracker`), not just a single cached value.
@MainActor
protocol DatabaseManaging: AnyObject {
    var databaseOperationTracker: OperationTracker<DatabaseOperationID> { get }
    func snapshots(for id: DDEVProjectRecord.ID) -> [DDEVSnapshot]
    func isLoadingSnapshots(for id: DDEVProjectRecord.ID) -> Bool
    func snapshotsError(for id: DDEVProjectRecord.ID) -> DDEVError?
    func fetchSnapshots(for id: DDEVProjectRecord.ID) async
    func diagnosticsMessage(for id: DDEVProjectRecord.ID, kind: DatabaseOperationID.Kind) -> String?

    func createSnapshot(for id: DDEVProjectRecord.ID, name: String?) async
    func restoreSnapshot(for id: DDEVProjectRecord.ID, approot: String, name: String) async
    func deleteSnapshot(for id: DDEVProjectRecord.ID, name: String) async
    func exportDatabase(for id: DDEVProjectRecord.ID, to destination: URL, compression: DDEV.ExportCompression) async
    func importDatabase(for id: DDEVProjectRecord.ID, from source: URL) async
    func importFiles(for id: DDEVProjectRecord.ID, approot: String, from source: URL) async
    func checkDatabaseMatch(for id: DDEVProjectRecord.ID, approot: String) async
    func volumeDatabaseVersion(for id: DDEVProjectRecord.ID, approot: String) async
}

/// `ProjectStore`'s maintenance slice: Xdebug's toggle-with-known-state, XHGui's toggle (also
/// driving xhprof, which shares the same switch in the default configuration), and project
/// deletion. Kept separate from `DatabaseManaging` since none of this is database-specific, and
/// separate from `ProjectLifecycleControlling`'s `operationTracker` so an Xdebug toggle doesn't
/// make the Start/Stop/Restart buttons spin.
@MainActor
protocol ProjectMaintaining: AnyObject {
    var maintenanceOperationTracker: OperationTracker<MaintenanceOperationID> { get }
    /// Set by Finder Sync's "Delete DDEV Project" hand-off right before it opens Project Detail's
    /// window, since that `ddock://` hand-off has no view of its own to host a confirmation dialog.
    /// The opened `ProjectDetailView` reads this once, stages its own `pendingDelete`, and clears it.
    var pendingFinderDelete: DDEVProjectRecord.ID? { get set }
    func xdebugEnabled(for id: DDEVProjectRecord.ID) -> Bool
    func isLoadingXdebugStatus(for id: DDEVProjectRecord.ID) -> Bool
    func fetchXdebugStatus(for id: DDEVProjectRecord.ID, approot: String) async
    func toggleXdebug(for id: DDEVProjectRecord.ID, approot: String) async
    func setXHGui(enabled: Bool, for id: DDEVProjectRecord.ID, approot: String) async
    func deleteProject(for id: DDEVProjectRecord.ID) async

    /// Detection/install state for the optional share-provider binaries - gates the ngrok/
    /// Cloudflared choices everywhere they're offered. Feature-scoped, not part of `Toolchain`/
    /// `AllToolStatuses`.
    var shareProviderAvailability: ShareProviderAvailability { get }

    /// This project's own `share_default_provider` override, read directly from
    /// `.ddev/config.yaml` since no ddev command exposes it as data - `nil` means no override
    /// (inherits the global default).
    func shareDefaultProvider(for id: DDEVProjectRecord.ID) -> String?
    func isLoadingShareDefaultProvider(for id: DDEVProjectRecord.ID) -> Bool
    func fetchShareDefaultProvider(for id: DDEVProjectRecord.ID, approot: String) async
    /// `nil` clears the override (writes an empty value, reverting to inheriting global).
    func setShareDefaultProvider(_ provider: DDEVTerminalCommand.ShareProvider?, for id: DDEVProjectRecord.ID, approot: String) async
}

/// Named busy-state queries over `maintenanceOperationTracker`, so callers (row views) don't
/// construct `MaintenanceOperationID` values themselves to ask "is this row's action pending?".
extension ProjectMaintaining {
    func isTogglingXdebug(for id: DDEVProjectRecord.ID) -> Bool {
        maintenanceOperationTracker.isPending(MaintenanceOperationID(projectID: id, kind: .toggleXdebug))
    }

    /// `currentlyEnabled` is the value *before* toggling - the pending operation targets the
    /// opposite state, matching `XHGuiToggleRow`'s `Toggle` semantics.
    func isTogglingXHGui(currentlyEnabled: Bool, for id: DDEVProjectRecord.ID) -> Bool {
        maintenanceOperationTracker.isPending(MaintenanceOperationID(projectID: id, kind: .setXHGui(!currentlyEnabled)))
    }

    /// True if any provider choice - including "Use Global Default" (`nil`) - is mid-write for
    /// this project.
    func isSettingShareDefaultProvider(for id: DDEVProjectRecord.ID) -> Bool {
        DDEVTerminalCommand.ShareProvider.allCases
            .map { MaintenanceOperationID(projectID: id, kind: .setShareDefaultProvider($0)) }
            .contains { maintenanceOperationTracker.isPending($0) }
            || maintenanceOperationTracker.isPending(MaintenanceOperationID(projectID: id, kind: .setShareDefaultProvider(nil)))
    }
}

/// Named busy-state queries over `databaseOperationTracker`, so callers (row views) don't
/// construct `DatabaseOperationID` values themselves to ask "is this row's action pending?" -
/// mirrors `ProjectMaintaining`'s queries above.
extension DatabaseManaging {
    func isCreatingSnapshot(for id: DDEVProjectRecord.ID) -> Bool {
        databaseOperationTracker.isPending(DatabaseOperationID(projectID: id, kind: .createSnapshot))
    }

    func isRestoringSnapshot(_ name: String, for id: DDEVProjectRecord.ID) -> Bool {
        databaseOperationTracker.isPending(DatabaseOperationID(projectID: id, kind: .restoreSnapshot(name)))
            || databaseOperationTracker.isPending(DatabaseOperationID(projectID: id, kind: .snapshotThenRestore(name)))
    }

    func isDeletingSnapshot(_ name: String, for id: DDEVProjectRecord.ID) -> Bool {
        databaseOperationTracker.isPending(DatabaseOperationID(projectID: id, kind: .deleteSnapshot(name)))
    }

    func isExportingDatabase(for id: DDEVProjectRecord.ID) -> Bool {
        databaseOperationTracker.isPending(DatabaseOperationID(projectID: id, kind: .exportDatabase))
    }

    func isImportingDatabase(for id: DDEVProjectRecord.ID) -> Bool {
        databaseOperationTracker.isPending(DatabaseOperationID(projectID: id, kind: .importDatabase))
            || databaseOperationTracker.isPending(DatabaseOperationID(projectID: id, kind: .snapshotThenImportDatabase))
    }

    func isImportingFiles(for id: DDEVProjectRecord.ID) -> Bool {
        databaseOperationTracker.isPending(DatabaseOperationID(projectID: id, kind: .importFiles))
    }

    func isRunningDiagnostic(_ kind: DatabaseOperationID.Kind, for id: DDEVProjectRecord.ID) -> Bool {
        databaseOperationTracker.isPending(DatabaseOperationID(projectID: id, kind: kind))
    }

    /// True if the snapshot taken just before a restore/import hand-off failed, so the caller can
    /// abort without touching the live database. See `createSnapshotThenRestore`/
    /// `createSnapshotThenImportDatabase` below.
    func snapshotCreationFailed(for id: DDEVProjectRecord.ID) -> Bool {
        databaseOperationTracker.error(for: DatabaseOperationID(projectID: id, kind: .createSnapshot)) != nil
    }

    /// Per ticket 04's decision: on success, auto-proceed to the original action rather than
    /// requiring a second explicit confirmation; on failure, abort without touching the live
    /// database and let the snapshot-creation error surface instead. Spans both steps under one
    /// `snapshotThenRestore` tracker id (in addition to each step's own id) so the target
    /// snapshot's row stays busy for the combo's whole duration, not just its own step - see
    /// `isRestoringSnapshot`.
    func createSnapshotThenRestore(for id: DDEVProjectRecord.ID, approot: String, snapshot: DDEVSnapshot) async {
        await databaseOperationTracker.run(DatabaseOperationID(projectID: id, kind: .snapshotThenRestore(snapshot.name))) {
            await createSnapshot(for: id, name: nil)
            guard !snapshotCreationFailed(for: id) else { return }
            await restoreSnapshot(for: id, approot: approot, name: snapshot.name)
        }
    }

    /// See `createSnapshotThenRestore` above - same shape, targeting Import instead of Restore.
    func createSnapshotThenImportDatabase(for id: DDEVProjectRecord.ID, from source: URL) async {
        await databaseOperationTracker.run(DatabaseOperationID(projectID: id, kind: .snapshotThenImportDatabase)) {
            await createSnapshot(for: id, name: nil)
            guard !snapshotCreationFailed(for: id) else { return }
            await importDatabase(for: id, from: source)
        }
    }
}

extension ProjectStore: ProjectListing, ProjectDetailCaching, ProjectLifecycleControlling, DatabaseManaging, ProjectMaintaining {}

/// What the List/menu-bar surfaces need from `ProjectStore`: the project list, lifecycle actions,
/// and maintenance actions (Xdebug/XHGui/delete/share-provider).
typealias ProjectListStore = any ProjectListing & ProjectLifecycleControlling & ProjectMaintaining

/// What a Project Detail window needs from `ProjectStore`: every role slice.
typealias ProjectDetailStore = any ProjectListing & ProjectDetailCaching & ProjectLifecycleControlling
    & DatabaseManaging & ProjectMaintaining

/// What Database Detail needs from `ProjectStore`: lifecycle (for GUI client hand-off) plus
/// database management.
typealias DatabaseDetailStore = any ProjectLifecycleControlling & DatabaseManaging
