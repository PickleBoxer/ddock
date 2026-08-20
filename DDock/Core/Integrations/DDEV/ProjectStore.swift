import Foundation
import Observation

/// One project's full accumulated state: its record (list-wave fields, plus the describe wave once
/// fetched) alongside the window-scoped loadables that used to be siblings across three separate
/// `KeyedLoadable` dictionaries (detail, snapshots, live Xdebug status). A class, not a struct - so
/// mutating one project's state (toggling its Xdebug, fetching its snapshots) only triggers
/// Observation on this one instance, not on `ProjectStore.entries` as a whole; only a routine
/// list-wave refresh (which legitimately can change any project) invalidates the whole dictionary.
@Observable
@MainActor
private final class ProjectEntry {
    var record: DDEVProjectRecord
    var detail: Loadable<DDEVProjectRecord.DescribeFields?>
    var snapshots: Loadable<[DDEVSnapshot]>
    let xdebugStatus = Loadable<Bool>(emptyValue: false)

    init(record: DDEVProjectRecord) {
        self.record = record
        detail = Loadable(emptyValue: nil)
        snapshots = Loadable(emptyValue: [])
    }
}

/// Single source of truth for DDEV project state: the list, each project's fetched detail, and
/// lifecycle actions - shared by every List/Project Detail surface so none of them can disagree.
///
/// A project's list data, detail data, snapshots, and live Xdebug status are all fields on one
/// `ProjectEntry` in `entries`, not siblings across separate keyed caches (ticket 03). Reading
/// through `entries[id]` is always non-mutating (no `KeyedLoadable`-style lazy-insert-on-read), so
/// there's no separate "peek" accessor needed to keep view-body reads safe - `entries` is only ever
/// populated by `mergeListWave(_:)`, an explicit write during `fetchProjects()`.
@Observable
@MainActor
final class ProjectStore {
    private var entries: [DDEVProjectRecord.ID: ProjectEntry] = [:]
    /// `list -j`'s own response order - `entries` is a `Dictionary`, which has none.
    private var order: [DDEVProjectRecord.ID] = []
    private let projectsLoadable = Loadable<[DDEVProjectRecord]>(emptyValue: [])
    var projects: [DDEVProjectRecord] { order.compactMap { entries[$0]?.record } }
    var isLoading: Bool { projectsLoadable.isLoading }
    var error: DDEVError? { projectsLoadable.error }
    var isRefreshing: Bool { projectsLoadable.isRefreshing }

    /// One lock per project, covering every mutating action against it (ADR-0011) - shared with
    /// `AddonStore` and Settings' Maintenance/Global panes via `Container`, so a lock acquired
    /// through any of them is visible to all.
    let operationLock: ProjectOperationLock
    private let ddev: any ProjectFetchExecuting & ProjectLifecycleExecuting & DatabaseOperationExecuting & ProjectMaintenanceExecuting
    let shareProviderAvailability: ShareProviderAvailability

    init(
        ddev: any ProjectFetchExecuting & ProjectLifecycleExecuting & DatabaseOperationExecuting & ProjectMaintenanceExecuting,
        shareProviderAvailability: ShareProviderAvailability,
        operationLock: ProjectOperationLock
    ) {
        self.ddev = ddev
        self.shareProviderAvailability = shareProviderAvailability
        self.operationLock = operationLock
    }

    func fetchProjects() async {
        await projectsLoadable.fetch { [self] () async throws(DDEVError) in
            try await ddev.fetchProjects()
        }
        mergeListWave(projectsLoadable.value)
    }

    /// Rebuilds `entries` from a fresh list-wave decode: a project already known keeps its existing
    /// `ProjectEntry` (and thus its describe wave, snapshots, and live Xdebug status) with only its
    /// list-wave fields refreshed; a genuinely new project gets a fresh entry; a project that's
    /// disappeared (deleted, or removed outside DDock's knowledge) is dropped, pruning its
    /// window-scoped caches along with it.
    private func mergeListWave(_ freshRecords: [DDEVProjectRecord]) {
        order = freshRecords.map(\.id)
        var merged: [DDEVProjectRecord.ID: ProjectEntry] = [:]
        for var fresh in freshRecords {
            if let existing = entries[fresh.id] {
                fresh.describeWave = existing.record.describeWave
                existing.record = fresh
                merged[fresh.id] = existing
            } else {
                merged[fresh.id] = ProjectEntry(record: fresh)
            }
        }
        entries = merged
    }

    func detail(for id: DDEVProjectRecord.ID) -> DDEVProjectRecord? { entries[id]?.record }
    func isLoadingDetail(for id: DDEVProjectRecord.ID) -> Bool { entries[id]?.detail.isLoading ?? true }
    func detailError(for id: DDEVProjectRecord.ID) -> DDEVError? { entries[id]?.detail.error }
    func isRefreshingDetail(for id: DDEVProjectRecord.ID) -> Bool { entries[id]?.detail.isRefreshing ?? false }

    func fetchDetail(for id: DDEVProjectRecord.ID) async {
        guard let entry = entries[id] else { return }
        await entry.detail.fetch { [self] () async throws(DDEVError) in
            try await ddev.describe(id)
        }
        if let fields = entry.detail.value {
            entry.record.apply(fields)
        }
    }

    /// Called when a Project Detail window closes (or its project is deleted), so these
    /// window-scoped caches don't grow unbounded as the user browses many projects over the app's
    /// lifetime. Deliberately excludes `xdebugStatus` - see `ProjectMaintaining`'s doc comment.
    func evict(for id: DDEVProjectRecord.ID) {
        guard let entry = entries[id] else { return }
        entry.detail = Loadable(emptyValue: nil)
        entry.snapshots = Loadable(emptyValue: [])
        entry.record.describeWave = nil
        shareDefaultProviderLoadables.evict(id)
    }

    func start(for id: DDEVProjectRecord.ID) async { await perform(.start, for: id) }
    func stop(for id: DDEVProjectRecord.ID) async { await perform(.stop, for: id) }
    func restart(for id: DDEVProjectRecord.ID) async { await perform(.restart, for: id) }

    func launchGUIClient(_ command: String, at approot: String) async {
        await ddev.launchGUIClient(command, at: approot)
    }

    /// Used by Finder Sync's "info" action, which may run before any window has fetched the list.
    func project(withApproot approot: String) async -> DDEVProjectRecord? {
        await fetchProjects()
        return projects.first { $0.approot == approot }
    }

    private func perform(_ command: DDEV.LifecycleCommand, for id: DDEVProjectRecord.ID) async {
        await operationLock.performAction(.lifecycle(command), for: id, action: {
            () async throws(DDEVError) in try await ddev.perform(command, for: id)
        }, refetch: {
            await self.fetchProjects()
            if self.entries[id]?.detail.hasBeenRequested == true { await self.fetchDetail(for: id) }
        })
    }

    // MARK: - Database management

    /// Read-only, so it's tracked entirely separately from `operationLock` (ADR-0011: "read-only
    /// fetches never participate in either lock") - just enough bookkeeping to show a spinner and
    /// capture the result text, mirroring what `OperationTracker` already does.
    private let diagnosticsTracker = OperationTracker<DiagnosticsKey>()
    private var diagnosticsMessages: [DiagnosticsKey: String] = [:]

    private struct DiagnosticsKey: Hashable {
        let projectID: DDEVProjectRecord.ID
        let diagnostic: DatabaseDiagnostic
    }

    func snapshots(for id: DDEVProjectRecord.ID) -> [DDEVSnapshot] { entries[id]?.snapshots.value ?? [] }
    func isLoadingSnapshots(for id: DDEVProjectRecord.ID) -> Bool { entries[id]?.snapshots.isLoading ?? true }
    func snapshotsError(for id: DDEVProjectRecord.ID) -> DDEVError? { entries[id]?.snapshots.error }

    func fetchSnapshots(for id: DDEVProjectRecord.ID) async {
        guard let entry = entries[id] else { return }
        await entry.snapshots.fetch { [self] () async throws(DDEVError) in
            try await ddev.listSnapshots(id)
        }
    }

    func diagnosticsMessage(for id: DDEVProjectRecord.ID, diagnostic: DatabaseDiagnostic) -> String? {
        diagnosticsMessages[DiagnosticsKey(projectID: id, diagnostic: diagnostic)]
    }

    func isRunningDiagnostic(_ diagnostic: DatabaseDiagnostic, for id: DDEVProjectRecord.ID) -> Bool {
        diagnosticsTracker.isPending(DiagnosticsKey(projectID: id, diagnostic: diagnostic))
    }

    func createSnapshot(for id: DDEVProjectRecord.ID, name: String? = nil) async {
        await operationLock.performAction(.createSnapshot, for: id, action: {
            () async throws(DDEVError) in try await ddev.createSnapshot(id, name: name)
        }, refetch: {
            await self.fetchSnapshots(for: id)
        })
    }

    func restoreSnapshot(for id: DDEVProjectRecord.ID, approot: String, name: String) async {
        await operationLock.performAction(.restoreSnapshot(name), for: id, action: {
            () async throws(DDEVError) in try await ddev.restoreSnapshot(name: name, approot: approot)
        }, refetch: {
            await self.fetchDetail(for: id)
        })
    }

    func deleteSnapshot(for id: DDEVProjectRecord.ID, name: String) async {
        await operationLock.performAction(.deleteSnapshot(name), for: id, action: {
            () async throws(DDEVError) in try await ddev.deleteSnapshot(id, name: name)
        }, refetch: {
            await self.fetchSnapshots(for: id)
        })
    }

    func exportDatabase(for id: DDEVProjectRecord.ID, to destination: URL, compression: DDEV.ExportCompression) async {
        await operationLock.performAction(.exportDatabase, for: id, action: {
            () async throws(DDEVError) in try await ddev.exportDatabase(id, to: destination, compression: compression)
        }, refetch: {})
    }

    func importDatabase(for id: DDEVProjectRecord.ID, from source: URL) async {
        await operationLock.performAction(.importDatabase, for: id, action: {
            () async throws(DDEVError) in try await ddev.importDatabase(id, from: source)
        }, refetch: {
            await self.fetchDetail(for: id)
        })
    }

    func importFiles(for id: DDEVProjectRecord.ID, approot: String, from source: URL) async {
        await operationLock.performAction(.importFiles, for: id, action: {
            () async throws(DDEVError) in try await ddev.importFiles(approot: approot, from: source)
        }, refetch: {})
    }

    /// Read-only diagnostics: no refetch, just capture the message text for display on success.
    func checkDatabaseMatch(for id: DDEVProjectRecord.ID, approot: String) async {
        await runDiagnostic(.checkDatabaseMatch, for: id) { () async throws(DDEVError) in try await ddev.checkDatabaseMatch(approot: approot) }
    }

    func volumeDatabaseVersion(for id: DDEVProjectRecord.ID, approot: String) async {
        await runDiagnostic(.volumeDatabaseVersion, for: id) { () async throws(DDEVError) in try await ddev.volumeDatabaseVersion(approot: approot) }
    }

    private func runDiagnostic(
        _ diagnostic: DatabaseDiagnostic, for id: DDEVProjectRecord.ID, _ query: () async throws(DDEVError) -> String
    ) async {
        let key = DiagnosticsKey(projectID: id, diagnostic: diagnostic)
        diagnosticsMessages[key] = nil
        await diagnosticsTracker.run(key) { () async throws(DDEVError) in
            diagnosticsMessages[key] = try await query()
        }
    }

    /// Per ADR-0011: on success, auto-proceeds to the restore rather than requiring a second
    /// explicit confirmation; on failure, aborts without touching the live database. Both steps run
    /// under one `operationLock` acquisition (`.restoreSnapshot(snapshot.name)`) rather than two
    /// separate lock cycles, so nothing else can slip in for this project between "snapshot
    /// created" and "restore started" - no dedicated combo-spanning id needed.
    func createSnapshotThenRestore(for id: DDEVProjectRecord.ID, approot: String, snapshot: DDEVSnapshot) async {
        await operationLock.performAction(.restoreSnapshot(snapshot.name), for: id, action: {
            () async throws(DDEVError) in
            try await ddev.createSnapshot(id, name: nil)
            try await ddev.restoreSnapshot(name: snapshot.name, approot: approot)
        }, refetch: {
            await self.fetchSnapshots(for: id)
            await self.fetchDetail(for: id)
        })
    }

    /// See `createSnapshotThenRestore` above - same shape, targeting Import instead of Restore.
    func createSnapshotThenImportDatabase(for id: DDEVProjectRecord.ID, from source: URL) async {
        await operationLock.performAction(.importDatabase, for: id, action: {
            () async throws(DDEVError) in
            try await ddev.createSnapshot(id, name: nil)
            try await ddev.importDatabase(id, from: source)
        }, refetch: {
            await self.fetchSnapshots(for: id)
            await self.fetchDetail(for: id)
        })
    }

    // MARK: - Maintenance (Xdebug / XHGui / project deletion)

    var pendingFinderDelete: DDEVProjectRecord.ID?

    /// Pure reads, safe from a view body/`Binding` getter (`ProjectActionMenu.xdebugMenuItem`),
    /// which SwiftUI evaluates mid view-graph-update - `entries[id]` never lazily inserts, unlike
    /// `KeyedLoadable`'s old `value(for:)`, so there's nothing here that could trigger an
    /// AttributeGraph "setting value during update" crash.
    func xdebugEnabled(for id: DDEVProjectRecord.ID) -> Bool { entries[id]?.xdebugStatus.value ?? false }
    func isLoadingXdebugStatus(for id: DDEVProjectRecord.ID) -> Bool { entries[id]?.xdebugStatus.isLoading ?? true }

    func fetchXdebugStatus(for id: DDEVProjectRecord.ID, approot: String) async {
        guard let entry = entries[id] else { return }
        await entry.xdebugStatus.fetch { [self] () async throws(DDEVError) in
            try await ddev.xdebugStatus(approot: approot)
        }
    }

    func toggleXdebug(for id: DDEVProjectRecord.ID, approot: String) async {
        await operationLock.performAction(.toggleXdebug, for: id, action: {
            () async throws(DDEVError) in try await ddev.toggleXdebug(approot: approot)
        }, refetch: {
            await self.fetchXdebugStatus(for: id, approot: approot)
        })
    }

    func setXHGui(enabled: Bool, for id: DDEVProjectRecord.ID, approot: String) async {
        await operationLock.performAction(.setXHGui(enabled), for: id, action: {
            () async throws(DDEVError) in try await ddev.setXHGui(enabled: enabled, approot: approot)
        }, refetch: {
            await self.fetchDetail(for: id)
        })
    }

    /// Evicts the window-scoped caches regardless of outcome refresh, then refetches the list - a
    /// deleted project simply stops appearing once `list` no longer reports it, at which point
    /// `mergeListWave(_:)` drops its entry entirely.
    func deleteProject(for id: DDEVProjectRecord.ID) async {
        await operationLock.performAction(.delete, for: id, action: {
            () async throws(DDEVError) in try await ddev.deleteProject(id)
        }, refetch: {
            self.evict(for: id)
            await self.fetchProjects()
        })
    }

    // MARK: - Share providers

    /// Doesn't fold into `entries` - a per-project settings surface (ticket 07's Project Config
    /// page) will own reading this fresh only while it's open, never cached alongside the rest of
    /// a project's state the way this `KeyedLoadable` does today.
    private let shareDefaultProviderLoadables = KeyedLoadable<DDEVProjectRecord.ID, String?>(emptyValue: nil)

    func shareDefaultProvider(for id: DDEVProjectRecord.ID) -> String? { shareDefaultProviderLoadables.value(for: id) }
    func isLoadingShareDefaultProvider(for id: DDEVProjectRecord.ID) -> Bool { shareDefaultProviderLoadables.isLoading(for: id) }

    func fetchShareDefaultProvider(for id: DDEVProjectRecord.ID, approot: String) async {
        await shareDefaultProviderLoadables.fetch(for: id) { [self] () async throws(DDEVError) in
            ddev.projectShareDefaultProvider(approot: approot)
        }
    }

    func setShareDefaultProvider(_ provider: DDEVTerminalCommand.ShareProvider?, for id: DDEVProjectRecord.ID, approot: String) async {
        await operationLock.performAction(.setShareDefaultProvider(provider), for: id, action: {
            () async throws(DDEVError) in try await ddev.setProjectConfig(flag: "share-default-provider", value: provider?.rawValue ?? "", approot: approot)
        }, refetch: {
            await self.fetchShareDefaultProvider(for: id, approot: approot)
        })
    }

}
