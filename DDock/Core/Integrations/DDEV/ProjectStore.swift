import Foundation
import Observation

/// Single source of truth for DDEV project state: the list, each project's fetched detail, and
/// lifecycle actions - shared by every List/Project Detail surface so none of them can disagree.
@Observable
@MainActor
final class ProjectStore {
    private let projectsLoadable = Loadable<[DDEVProject]>(emptyValue: [])
    var projects: [DDEVProject] { projectsLoadable.value }
    var isLoading: Bool { projectsLoadable.isLoading }
    var error: DDEVError? { projectsLoadable.error }
    var isRefreshing: Bool { projectsLoadable.isRefreshing }

    private let detailLoadables = KeyedLoadable<DDEVProject.ID, DDEVProjectDetail?>(emptyValue: nil)
    /// Tracks in-flight start/stop/restart calls and their errors, keyed by project - shared across
    /// every window showing that project, so a pending action is never invisible to one of them.
    let operationTracker = OperationTracker<DDEVProject.ID>()
    private let ddev: any ProjectFetchExecuting & ProjectLifecycleExecuting & DatabaseOperationExecuting & ProjectMaintenanceExecuting
    let shareProviderAvailability: ShareProviderAvailability

    init(
        ddev: any ProjectFetchExecuting & ProjectLifecycleExecuting & DatabaseOperationExecuting & ProjectMaintenanceExecuting,
        shareProviderAvailability: ShareProviderAvailability
    ) {
        self.ddev = ddev
        self.shareProviderAvailability = shareProviderAvailability
    }

    func fetchProjects() async {
        await projectsLoadable.fetch { [self] () async throws(DDEVError) in
            try await ddev.fetchProjects()
        }
    }

    func detail(for id: DDEVProject.ID) -> DDEVProjectDetail? { detailLoadables.value(for: id) }
    func isLoadingDetail(for id: DDEVProject.ID) -> Bool { detailLoadables.isLoading(for: id) }
    func detailError(for id: DDEVProject.ID) -> DDEVError? { detailLoadables.error(for: id) }
    func isRefreshingDetail(for id: DDEVProject.ID) -> Bool { detailLoadables.isRefreshing(for: id) }

    func fetchDetail(for id: DDEVProject.ID) async {
        await detailLoadables.fetch(for: id) { [self] () async throws(DDEVError) in
            try await ddev.describe(id)
        }
    }

    /// Called when a Project Detail window closes (or its project is deleted), so these
    /// window-scoped caches don't grow unbounded as the user browses many projects over the app's
    /// lifetime. Deliberately excludes `xdebugStatusLoadables` - see `ProjectDetailCaching`.
    func evict(for id: DDEVProject.ID) {
        detailLoadables.evict(id)
        snapshotLoadables.evict(id)
        shareDefaultProviderLoadables.evict(id)
    }

    func start(for id: DDEVProject.ID) async { await perform(.start, for: id) }
    func stop(for id: DDEVProject.ID) async { await perform(.stop, for: id) }
    func restart(for id: DDEVProject.ID) async { await perform(.restart, for: id) }

    func launchGUIClient(_ command: String, at approot: String) async {
        await ddev.launchGUIClient(command, at: approot)
    }

    /// Used by Finder Sync's "info" action, which may run before any window has fetched the list.
    func project(withApproot approot: String) async -> DDEVProject? {
        await fetchProjects()
        return projects.first { $0.approot == approot }
    }

    private func perform(_ command: DDEV.LifecycleCommand, for id: DDEVProject.ID) async {
        await operationTracker.performAction(id, action: {
            () async throws(DDEVError) in try await ddev.perform(command, for: id)
        }, refetch: {
            await self.fetchProjects()
            if self.detailLoadables.hasLoadable(for: id) { await self.fetchDetail(for: id) }
        })
    }

    // MARK: - Database management

    private let snapshotLoadables = KeyedLoadable<DDEVProject.ID, [DDEVSnapshot]>(emptyValue: [])
    /// Keyed per project *and* per action (`DatabaseOperationID`), unlike lifecycle's project-only
    /// tracker - these actions are independent of each other.
    let databaseOperationTracker = OperationTracker<DatabaseOperationID>()
    private var diagnosticsMessages: [DatabaseOperationID: String] = [:]

    func snapshots(for id: DDEVProject.ID) -> [DDEVSnapshot] { snapshotLoadables.value(for: id) }
    func isLoadingSnapshots(for id: DDEVProject.ID) -> Bool { snapshotLoadables.isLoading(for: id) }
    func snapshotsError(for id: DDEVProject.ID) -> DDEVError? { snapshotLoadables.error(for: id) }

    func fetchSnapshots(for id: DDEVProject.ID) async {
        await snapshotLoadables.fetch(for: id) { [self] () async throws(DDEVError) in
            try await ddev.listSnapshots(id)
        }
    }

    func diagnosticsMessage(for id: DDEVProject.ID, kind: DatabaseOperationID.Kind) -> String? {
        diagnosticsMessages[DatabaseOperationID(projectID: id, kind: kind)]
    }

    func createSnapshot(for id: DDEVProject.ID, name: String? = nil) async {
        await performDatabaseOperation(.createSnapshot, for: id, action: {
            () async throws(DDEVError) in try await ddev.createSnapshot(id, name: name)
        }, refetch: {
            await self.fetchSnapshots(for: id)
        })
    }

    func restoreSnapshot(for id: DDEVProject.ID, approot: String, name: String) async {
        await performDatabaseOperation(.restoreSnapshot(name), for: id, action: {
            () async throws(DDEVError) in try await ddev.restoreSnapshot(name: name, approot: approot)
        }, refetch: {
            await self.fetchDetail(for: id)
        })
    }

    func deleteSnapshot(for id: DDEVProject.ID, name: String) async {
        await performDatabaseOperation(.deleteSnapshot(name), for: id, action: {
            () async throws(DDEVError) in try await ddev.deleteSnapshot(id, name: name)
        }, refetch: {
            await self.fetchSnapshots(for: id)
        })
    }

    func exportDatabase(for id: DDEVProject.ID, to destination: URL, compression: DDEV.ExportCompression) async {
        await performDatabaseOperation(.exportDatabase, for: id, action: {
            () async throws(DDEVError) in try await ddev.exportDatabase(id, to: destination, compression: compression)
        }, refetch: {})
    }

    func importDatabase(for id: DDEVProject.ID, from source: URL) async {
        await performDatabaseOperation(.importDatabase, for: id, action: {
            () async throws(DDEVError) in try await ddev.importDatabase(id, from: source)
        }, refetch: {
            await self.fetchDetail(for: id)
        })
    }

    func importFiles(for id: DDEVProject.ID, approot: String, from source: URL) async {
        await performDatabaseOperation(.importFiles, for: id, action: {
            () async throws(DDEVError) in try await ddev.importFiles(approot: approot, from: source)
        }, refetch: {})
    }

    /// Read-only diagnostics: no refetch, just capture the message text for display on success.
    func checkDatabaseMatch(for id: DDEVProject.ID, approot: String) async {
        let opID = DatabaseOperationID(projectID: id, kind: .checkDatabaseMatch)
        diagnosticsMessages[opID] = nil
        await databaseOperationTracker.run(opID) { () async throws(DDEVError) in
            diagnosticsMessages[opID] = try await ddev.checkDatabaseMatch(approot: approot)
        }
    }

    func volumeDatabaseVersion(for id: DDEVProject.ID, approot: String) async {
        let opID = DatabaseOperationID(projectID: id, kind: .volumeDatabaseVersion)
        diagnosticsMessages[opID] = nil
        await databaseOperationTracker.run(opID) { () async throws(DDEVError) in
            diagnosticsMessages[opID] = try await ddev.volumeDatabaseVersion(approot: approot)
        }
    }

    private func performDatabaseOperation(
        _ kind: DatabaseOperationID.Kind,
        for id: DDEVProject.ID,
        action: () async throws(DDEVError) -> Void,
        refetch: () async -> Void
    ) async {
        await databaseOperationTracker.performAction(DatabaseOperationID(projectID: id, kind: kind), action: action, refetch: refetch)
    }

    // MARK: - Maintenance (Xdebug / XHGui / project deletion)

    private let xdebugStatusLoadables = KeyedLoadable<DDEVProject.ID, Bool>(emptyValue: false)
    /// Kept separate from `operationTracker` - these actions are unrelated to lifecycle state and
    /// shouldn't make the Start/Stop/Restart buttons spin while one of them is in flight.
    let maintenanceOperationTracker = OperationTracker<MaintenanceOperationID>()
    var pendingFinderDelete: DDEVProject.ID?

    // Pure reads - `KeyedLoadable`'s lazy-insert must never run from here. Both are called
    // directly from view bodies/`Binding` getters (`ProjectActionMenu.xdebugMenuItem`), which
    // SwiftUI evaluates mid view-graph-update; mutating `xdebugStatusLoadables` (an `@Observable`
    // property) from there is an AttributeGraph "setting value during update" crash, not just a
    // style nit. `fetchXdebugStatus` below is the only place that may insert - it only ever runs
    // from a `.task`, never synchronously during a view update.
    func xdebugEnabled(for id: DDEVProject.ID) -> Bool { xdebugStatusLoadables.peekValue(for: id) ?? false }
    func isLoadingXdebugStatus(for id: DDEVProject.ID) -> Bool { xdebugStatusLoadables.peekIsLoading(for: id) ?? true }

    func fetchXdebugStatus(for id: DDEVProject.ID, approot: String) async {
        await xdebugStatusLoadables.fetch(for: id) { [self] () async throws(DDEVError) in
            try await ddev.xdebugStatus(approot: approot)
        }
    }

    func toggleXdebug(for id: DDEVProject.ID, approot: String) async {
        await maintenanceOperationTracker.performAction(MaintenanceOperationID(projectID: id, kind: .toggleXdebug), action: {
            () async throws(DDEVError) in try await ddev.toggleXdebug(approot: approot)
        }, refetch: {
            await self.fetchXdebugStatus(for: id, approot: approot)
        })
    }

    func setXHGui(enabled: Bool, for id: DDEVProject.ID, approot: String) async {
        await maintenanceOperationTracker.performAction(MaintenanceOperationID(projectID: id, kind: .setXHGui(enabled)), action: {
            () async throws(DDEVError) in try await ddev.setXHGui(enabled: enabled, approot: approot)
        }, refetch: {
            await self.fetchDetail(for: id)
        })
    }

    /// Evicts the window-scoped caches regardless of outcome refresh, then refetches the list - a
    /// deleted project simply stops appearing once `list` no longer reports it.
    func deleteProject(for id: DDEVProject.ID) async {
        await maintenanceOperationTracker.performAction(MaintenanceOperationID(projectID: id, kind: .delete), action: {
            () async throws(DDEVError) in try await ddev.deleteProject(id)
        }, refetch: {
            self.evict(for: id)
            await self.fetchProjects()
        })
    }

    // MARK: - Share providers

    private let shareDefaultProviderLoadables = KeyedLoadable<DDEVProject.ID, String?>(emptyValue: nil)

    func shareDefaultProvider(for id: DDEVProject.ID) -> String? { shareDefaultProviderLoadables.value(for: id) }
    func isLoadingShareDefaultProvider(for id: DDEVProject.ID) -> Bool { shareDefaultProviderLoadables.isLoading(for: id) }

    func fetchShareDefaultProvider(for id: DDEVProject.ID, approot: String) async {
        await shareDefaultProviderLoadables.fetch(for: id) { [self] () async throws(DDEVError) in
            ddev.projectShareDefaultProvider(approot: approot)
        }
    }

    func setShareDefaultProvider(_ provider: DDEVTerminalCommand.ShareProvider?, for id: DDEVProject.ID, approot: String) async {
        await maintenanceOperationTracker.performAction(MaintenanceOperationID(projectID: id, kind: .setShareDefaultProvider(provider)), action: {
            () async throws(DDEVError) in try await ddev.setProjectConfig(flag: "share-default-provider", value: provider?.rawValue ?? "", approot: approot)
        }, refetch: {
            await self.fetchShareDefaultProvider(for: id, approot: approot)
        })
    }

}
