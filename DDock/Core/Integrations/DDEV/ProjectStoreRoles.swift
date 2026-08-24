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
    /// Evicts every window-scoped cache for `id` (detail, snapshots). Deliberately excludes the
    /// live Xdebug/XHGui/XHProf status - each is also fed by the persistent List row's Debug menu,
    /// so evicting it here would blank that row's state while the app keeps running. The Project
    /// Config page isn't part of this at all - it reads fresh every time it opens, never cached
    /// here to begin with.
    func evict(for id: DDEVProjectRecord.ID)
}

/// `ProjectStore`'s lifecycle-orchestration slice: start/stop/restart and handing off to a
/// project's GUI client.
@MainActor
protocol ProjectLifecycleControlling: AnyObject {
    var operationLock: ProjectOperationLock { get }
    func start(for id: DDEVProjectRecord.ID) async
    func stop(for id: DDEVProjectRecord.ID) async
    func restart(for id: DDEVProjectRecord.ID) async
    func launchGUIClient(_ command: String, at approot: String) async
}

/// `ProjectStore`'s database-management slice: a project's snapshot list, plus the fallible
/// create/restore/delete/export/import/diagnostics actions. Kept separate from
/// `ProjectDetailCaching` since it's a materially larger, more fallible surface with its own
/// query helpers, not just a single cached value.
@MainActor
protocol DatabaseManaging: AnyObject {
    var operationLock: ProjectOperationLock { get }
    func snapshots(for id: DDEVProjectRecord.ID) -> [DDEVSnapshot]
    func isLoadingSnapshots(for id: DDEVProjectRecord.ID) -> Bool
    func snapshotsError(for id: DDEVProjectRecord.ID) -> DDEVError?
    func fetchSnapshots(for id: DDEVProjectRecord.ID) async
    /// Read-only - never touches `operationLock` (ADR-0011).
    func diagnosticsMessage(for id: DDEVProjectRecord.ID, diagnostic: DatabaseDiagnostic) -> String?
    func isRunningDiagnostic(_ diagnostic: DatabaseDiagnostic, for id: DDEVProjectRecord.ID) -> Bool

    func createSnapshot(for id: DDEVProjectRecord.ID, name: String?) async
    func restoreSnapshot(for id: DDEVProjectRecord.ID, approot: String, name: String) async
    func deleteSnapshot(for id: DDEVProjectRecord.ID, name: String) async
    func exportDatabase(for id: DDEVProjectRecord.ID, to destination: URL, compression: DDEV.ExportCompression) async
    func importDatabase(for id: DDEVProjectRecord.ID, from source: URL) async
    func importFiles(for id: DDEVProjectRecord.ID, approot: String, from source: URL) async
    func checkDatabaseMatch(for id: DDEVProjectRecord.ID, approot: String) async
    func volumeDatabaseVersion(for id: DDEVProjectRecord.ID, approot: String) async

    /// Direct requirements, not extension defaults - both need `ddev` directly (to inline both
    /// steps under one `operationLock` acquisition), which the protocol itself doesn't expose.
    /// Per ADR-0011: the project lock already keeps this project busy across both steps, so there's
    /// no dedicated combo-spanning id the way there used to be.
    func createSnapshotThenRestore(for id: DDEVProjectRecord.ID, approot: String, snapshot: DDEVSnapshot) async
    func createSnapshotThenImportDatabase(for id: DDEVProjectRecord.ID, from source: URL) async
}

/// `ProjectStore`'s maintenance slice: Xdebug's toggle-with-known-state, XHGui's and XHProf's
/// toggles (two independent profiling features gated by the project's effective `xhprof_mode` -
/// see `ProjectDetailRows.ProfilingToggleRow`), and project deletion. Kept separate from
/// `DatabaseManaging` since none of this is database-specific.
@MainActor
protocol ProjectMaintaining: AnyObject {
    var operationLock: ProjectOperationLock { get }
    /// Set by Finder Sync's "Delete DDEV Project" hand-off right before it opens Project Detail's
    /// window, since that `ddock://` hand-off has no view of its own to host a confirmation dialog.
    /// The opened `ProjectDetailView` reads this once, stages its own `pendingDelete`, and clears it.
    var pendingFinderDelete: DDEVProjectRecord.ID? { get set }
    func xdebugEnabled(for id: DDEVProjectRecord.ID) -> Bool
    func isLoadingXdebugStatus(for id: DDEVProjectRecord.ID) -> Bool
    func fetchXdebugStatus(for id: DDEVProjectRecord.ID, approot: String) async
    func setXdebug(enabled: Bool, for id: DDEVProjectRecord.ID, approot: String) async
    /// Mirrors the Xdebug trio above - a dedicated live `ddev xhgui status` load, not sourced from
    /// the describe wave, so a row/menu item showing this doesn't need it loaded at all.
    func xhguiEnabled(for id: DDEVProjectRecord.ID) -> Bool
    func isLoadingXHGuiStatus(for id: DDEVProjectRecord.ID) -> Bool
    func fetchXHGuiStatus(for id: DDEVProjectRecord.ID, approot: String) async
    func setXHGui(enabled: Bool, for id: DDEVProjectRecord.ID, approot: String) async
    /// The `xhprof_mode=prepend` counterpart to the XHGui trio above - same shape, genuinely
    /// separate underlying DDEV feature.
    func xhprofEnabled(for id: DDEVProjectRecord.ID) -> Bool
    func isLoadingXhprofStatus(for id: DDEVProjectRecord.ID) -> Bool
    func fetchXhprofStatus(for id: DDEVProjectRecord.ID, approot: String) async
    func setXhprof(enabled: Bool, for id: DDEVProjectRecord.ID, approot: String) async
    func deleteProject(for id: DDEVProjectRecord.ID) async

    /// Detection/install state for the optional share-provider binaries - gates the ngrok/
    /// Cloudflared choices everywhere they're offered. Feature-scoped, not part of `Toolchain`/
    /// `AllToolStatuses`.
    var shareProviderAvailability: ShareProviderAvailability { get }
}

/// Named busy-state queries over `operationLock`, so callers (row views) don't construct
/// `ProjectOperation` values themselves to ask "is this row's action pending?".
extension ProjectMaintaining {
    /// `currentlyEnabled` is the value *before* toggling - the pending operation targets the
    /// opposite state, matching `isTogglingXHGui`'s shape below.
    func isTogglingXdebug(currentlyEnabled: Bool, for id: DDEVProjectRecord.ID) -> Bool {
        operationLock.currentOperation(for: id) == .setXdebug(!currentlyEnabled)
    }

    /// `currentlyEnabled` is the value *before* toggling - the pending operation targets the
    /// opposite state, matching `ProfilingToggleRow`'s on/off semantics.
    func isTogglingXHGui(currentlyEnabled: Bool, for id: DDEVProjectRecord.ID) -> Bool {
        operationLock.currentOperation(for: id) == .setXHGui(!currentlyEnabled)
    }

    /// The `xhprof_mode=prepend` counterpart to `isTogglingXHGui` above.
    func isTogglingXhprof(currentlyEnabled: Bool, for id: DDEVProjectRecord.ID) -> Bool {
        operationLock.currentOperation(for: id) == .setXhprof(!currentlyEnabled)
    }
}

/// Named busy-state queries over `operationLock`, mirroring `ProjectMaintaining`'s queries above.
extension DatabaseManaging {
    func isCreatingSnapshot(for id: DDEVProjectRecord.ID) -> Bool {
        operationLock.currentOperation(for: id) == .createSnapshot
    }

    /// Also true while a `createSnapshotThenRestore` combo is in flight - it holds this same
    /// `.restoreSnapshot(name)` operation for its whole duration (ADR-0011).
    func isRestoringSnapshot(_ name: String, for id: DDEVProjectRecord.ID) -> Bool {
        operationLock.currentOperation(for: id) == .restoreSnapshot(name)
    }

    func isDeletingSnapshot(_ name: String, for id: DDEVProjectRecord.ID) -> Bool {
        operationLock.currentOperation(for: id) == .deleteSnapshot(name)
    }

    func isExportingDatabase(for id: DDEVProjectRecord.ID) -> Bool {
        operationLock.currentOperation(for: id) == .exportDatabase
    }

    /// Also true while a `createSnapshotThenImportDatabase` combo is in flight - see
    /// `isRestoringSnapshot`.
    func isImportingDatabase(for id: DDEVProjectRecord.ID) -> Bool {
        operationLock.currentOperation(for: id) == .importDatabase
    }

    func isImportingFiles(for id: DDEVProjectRecord.ID) -> Bool {
        operationLock.currentOperation(for: id) == .importFiles
    }
}

extension ProjectStore: ProjectListing, ProjectDetailCaching, ProjectLifecycleControlling, DatabaseManaging, ProjectMaintaining {}

/// What the List/menu-bar surfaces need from `ProjectStore`: the project list, lifecycle actions,
/// and maintenance actions (Xdebug/XHGui/XHProf/delete). Includes `ProjectDetailCaching` solely
/// for `fetchDetail(for:)` - the Debug submenu's profiling toggle needs a project's *effective*
/// `xhprof_mode` (`describeWave.xhprofMode`) to know whether to drive XHGui or XHProf, the same way
/// `ProfilingToggleRow` does on Project Detail.
typealias ProjectListStore = any ProjectListing & ProjectDetailCaching & ProjectLifecycleControlling & ProjectMaintaining

/// What a Project Detail window needs from `ProjectStore`: every role slice.
typealias ProjectDetailStore = any ProjectListing & ProjectDetailCaching & ProjectLifecycleControlling
    & DatabaseManaging & ProjectMaintaining

/// What Database Detail needs from `ProjectStore`: lifecycle (for GUI client hand-off) plus
/// database management.
typealias DatabaseDetailStore = any ProjectLifecycleControlling & DatabaseManaging
