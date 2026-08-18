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

    private var detailLoadables: [DDEVProject.ID: Loadable<DDEVProjectDetail?>] = [:]
    /// Tracks in-flight start/stop/restart calls and their errors, keyed by project - shared across
    /// every window showing that project, so a pending action is never invisible to one of them.
    let operationTracker = OperationTracker<DDEVProject.ID>()
    private let ddev: any DDEVExecuting
    private let cloudflared: any ToolIntegration

    init(ddev: any DDEVExecuting, cloudflared: any ToolIntegration) {
        self.ddev = ddev
        self.cloudflared = cloudflared
    }

    func fetchProjects() async {
        await projectsLoadable.fetch { () async throws(DDEVError) in
            try await ddev.fetchProjects()
        }
    }

    func detail(for id: DDEVProject.ID) -> DDEVProjectDetail? { detailLoadable(for: id).value }
    func isLoadingDetail(for id: DDEVProject.ID) -> Bool { detailLoadable(for: id).isLoading }
    func detailError(for id: DDEVProject.ID) -> DDEVError? { detailLoadable(for: id).error }
    func isRefreshingDetail(for id: DDEVProject.ID) -> Bool { detailLoadable(for: id).isRefreshing }

    func fetchDetail(for id: DDEVProject.ID) async {
        await detailLoadable(for: id).fetch { () async throws(DDEVError) in
            try await ddev.describe(id)
        }
    }

    /// Called when a Project Detail window closes, so its cache doesn't grow unbounded as the user
    /// browses many projects over the app's lifetime.
    func evictDetail(for id: DDEVProject.ID) {
        detailLoadables.removeValue(forKey: id)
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
            if self.detailLoadables[id] != nil { await self.fetchDetail(for: id) }
        })
    }

    private func detailLoadable(for id: DDEVProject.ID) -> Loadable<DDEVProjectDetail?> {
        if let existing = detailLoadables[id] { return existing }
        let loadable = Loadable<DDEVProjectDetail?>(emptyValue: nil)
        detailLoadables[id] = loadable
        return loadable
    }

    // MARK: - Database management

    private var snapshotLoadables: [DDEVProject.ID: Loadable<[DDEVSnapshot]>] = [:]
    /// Keyed per project *and* per action (`DatabaseOperationID`), unlike lifecycle's project-only
    /// tracker - these actions are independent of each other.
    let databaseOperationTracker = OperationTracker<DatabaseOperationID>()
    private var diagnosticsMessages: [DatabaseOperationID: String] = [:]

    func snapshots(for id: DDEVProject.ID) -> [DDEVSnapshot] { snapshotLoadable(for: id).value }
    func isLoadingSnapshots(for id: DDEVProject.ID) -> Bool { snapshotLoadable(for: id).isLoading }
    func snapshotsError(for id: DDEVProject.ID) -> DDEVError? { snapshotLoadable(for: id).error }

    func fetchSnapshots(for id: DDEVProject.ID) async {
        await snapshotLoadable(for: id).fetch { () async throws(DDEVError) in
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

    private func snapshotLoadable(for id: DDEVProject.ID) -> Loadable<[DDEVSnapshot]> {
        if let existing = snapshotLoadables[id] { return existing }
        let loadable = Loadable<[DDEVSnapshot]>(emptyValue: [])
        snapshotLoadables[id] = loadable
        return loadable
    }

    // MARK: - Maintenance (Xdebug / XHGui / project deletion)

    private var xdebugStatusLoadables: [DDEVProject.ID: Loadable<Bool>] = [:]
    /// Kept separate from `operationTracker` - these actions are unrelated to lifecycle state and
    /// shouldn't make the Start/Stop/Restart buttons spin while one of them is in flight.
    let maintenanceOperationTracker = OperationTracker<MaintenanceOperationID>()
    var pendingFinderDelete: DDEVProject.ID?

    // Pure reads - `xdebugStatusLoadable(for:)`'s lazy-insert must never run from here. Both are
    // called directly from view bodies/`Binding` getters (`ProjectActionMenu.xdebugMenuItem`),
    // which SwiftUI evaluates mid view-graph-update; mutating `xdebugStatusLoadables` (an
    // `@Observable` property) from there is an AttributeGraph "setting value during update"
    // crash, not just a style nit. `fetchXdebugStatus` below is the only place that may insert -
    // it only ever runs from a `.task`, never synchronously during a view update.
    func xdebugEnabled(for id: DDEVProject.ID) -> Bool { xdebugStatusLoadables[id]?.value ?? false }
    func isLoadingXdebugStatus(for id: DDEVProject.ID) -> Bool { xdebugStatusLoadables[id]?.isLoading ?? true }

    func fetchXdebugStatus(for id: DDEVProject.ID, approot: String) async {
        await xdebugStatusLoadable(for: id).fetch { () async throws(DDEVError) in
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

    /// Evicts the cached detail regardless of outcome refresh, then refetches the list - a
    /// deleted project simply stops appearing once `list` no longer reports it.
    func deleteProject(for id: DDEVProject.ID) async {
        await maintenanceOperationTracker.performAction(MaintenanceOperationID(projectID: id, kind: .delete), action: {
            () async throws(DDEVError) in try await ddev.deleteProject(id)
        }, refetch: {
            self.evictDetail(for: id)
            await self.fetchProjects()
        })
    }

    private func xdebugStatusLoadable(for id: DDEVProject.ID) -> Loadable<Bool> {
        if let existing = xdebugStatusLoadables[id] { return existing }
        let loadable = Loadable<Bool>(emptyValue: false)
        xdebugStatusLoadables[id] = loadable
        return loadable
    }

    // MARK: - Share providers

    private(set) var cloudflaredAvailable = false

    /// Fired once from `AppDelegate.applicationDidFinishLaunching`, mirroring `fetchProjects`'s
    /// own launch-time call - not from `init`, matching this codebase's convention of loading
    /// state from a `.task`/launch hook rather than as an init side effect.
    func refreshCloudflaredAvailability() async {
        cloudflaredAvailable = await cloudflared.status() == .ready
    }

    private var shareDefaultProviderLoadables: [DDEVProject.ID: Loadable<String?>] = [:]

    func shareDefaultProvider(for id: DDEVProject.ID) -> String? { shareDefaultProviderLoadable(for: id).value }
    func isLoadingShareDefaultProvider(for id: DDEVProject.ID) -> Bool { shareDefaultProviderLoadable(for: id).isLoading }

    func fetchShareDefaultProvider(for id: DDEVProject.ID, approot: String) async {
        await shareDefaultProviderLoadable(for: id).fetch { () async throws(DDEVError) in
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

    private func shareDefaultProviderLoadable(for id: DDEVProject.ID) -> Loadable<String?> {
        if let existing = shareDefaultProviderLoadables[id] { return existing }
        let loadable = Loadable<String?>(emptyValue: nil)
        shareDefaultProviderLoadables[id] = loadable
        return loadable
    }
}
