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
    /// Deliberately excludes the live Xdebug status - it's also fed by the persistent List row's
    /// Debug menu, so evicting it here would blank that row's Xdebug state while the app keeps running.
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

/// `ProjectStore`'s maintenance slice: Xdebug's toggle-with-known-state, XHGui's toggle (also
/// driving xhprof, which shares the same switch in the default configuration), and project
/// deletion. Kept separate from `DatabaseManaging` since none of this is database-specific.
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

/// Named busy-state queries over `operationLock`, so callers (row views) don't construct
/// `ProjectOperation` values themselves to ask "is this row's action pending?".
extension ProjectMaintaining {
    func isTogglingXdebug(for id: DDEVProjectRecord.ID) -> Bool {
        operationLock.currentOperation(for: id) == .toggleXdebug
    }

    /// `currentlyEnabled` is the value *before* toggling - the pending operation targets the
    /// opposite state, matching `XHGuiToggleRow`'s `Toggle` semantics.
    func isTogglingXHGui(currentlyEnabled: Bool, for id: DDEVProjectRecord.ID) -> Bool {
        operationLock.currentOperation(for: id) == .setXHGui(!currentlyEnabled)
    }

    /// True regardless of *which* provider choice is mid-write for this project - including
    /// "Use Global Default" (`nil`).
    func isSettingShareDefaultProvider(for id: DDEVProjectRecord.ID) -> Bool {
        guard case .setShareDefaultProvider = operationLock.currentOperation(for: id) else { return false }
        return true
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
/// and maintenance actions (Xdebug/XHGui/delete/share-provider).
typealias ProjectListStore = any ProjectListing & ProjectLifecycleControlling & ProjectMaintaining

/// What a Project Detail window needs from `ProjectStore`: every role slice.
typealias ProjectDetailStore = any ProjectListing & ProjectDetailCaching & ProjectLifecycleControlling
    & DatabaseManaging & ProjectMaintaining

/// What Database Detail needs from `ProjectStore`: lifecycle (for GUI client hand-off) plus
/// database management.
typealias DatabaseDetailStore = any ProjectLifecycleControlling & DatabaseManaging
