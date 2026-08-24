import Foundation
import Observation

/// One project's full accumulated state: its record (list-wave fields, plus the describe wave once
/// fetched) alongside its window-scoped loadables (detail, snapshots, live Xdebug/XHGui/XHProf
/// status). A class, not a struct - so mutating one project's state (its Xdebug status, its
/// snapshots) only triggers Observation on this one instance, not on `ProjectStore.entries` as a
/// whole.
@Observable
@MainActor
private final class ProjectEntry {
    var record: DDEVProjectRecord
    /// Load state only - `Void`, not `DescribeFields?`. The fetched value itself is applied
    /// straight onto `record.describeWave` inside `fetchDetail`'s own closure, which is the only
    /// place anything reads it; storing it a second time here as `Loadable`'s own `value` would
    /// just be a duplicate copy of the same payload for no consumer.
    var detail: Loadable<Void>
    var snapshots: Loadable<[DDEVSnapshot]>
    let xdebugStatus = Loadable<Bool>(emptyValue: false)
    let xhguiStatus = Loadable<Bool>(emptyValue: false)
    let xhprofStatus = Loadable<Bool>(emptyValue: false)

    init(record: DDEVProjectRecord) {
        self.record = record
        detail = Loadable(emptyValue: ())
        snapshots = Loadable(emptyValue: [])
    }
}

/// Single source of truth for DDEV project state: the list, each project's fetched detail, and
/// lifecycle actions - shared by every List/Project Detail surface so none of them can disagree.
///
/// A project's list data, detail data, snapshots, and live Xdebug/XHGui/XHProf status are all
/// fields on one `ProjectEntry` in `entries`. Reading through `entries[id]` is always non-mutating,
/// so there's no separate "peek" accessor needed to keep view-body reads safe - `entries` is only
/// ever populated by `mergeListWave(_:)`, an explicit write during `fetchProjects()`.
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
    /// list-wave fields refreshed *in place*; a genuinely new project gets a fresh entry; a project
    /// that's disappeared (deleted, or removed outside DDock's knowledge) is dropped, pruning its
    /// window-scoped caches along with it.
    ///
    /// Deliberately never reassigns `entries` itself unless the set of project ids actually
    /// changed - `@Observable` tracks whole-property access, so `entries[id]` reads from *every*
    /// open Project Detail window register as a dependency on the whole dictionary, and reassigning
    /// it on every routine list refresh (e.g. app reactivation) would invalidate every open Detail
    /// window at once regardless of which project actually changed. Mutating `existing.record` in
    /// place instead only triggers Observation on that one `ProjectEntry` instance, so a refresh
    /// with the same project set - the common case - never touches `entries` and costs nothing for
    /// windows showing other projects.
    private func mergeListWave(_ freshRecords: [DDEVProjectRecord]) {
        order = freshRecords.map(\.id)

        for var fresh in freshRecords {
            if let existing = entries[fresh.id] {
                fresh.describeWave = existing.record.describeWave
                existing.record = fresh
            } else {
                entries[fresh.id] = ProjectEntry(record: fresh)
            }
        }

        let freshIDs = Set(order)
        let staleIDs = entries.keys.filter { !freshIDs.contains($0) }
        for staleID in staleIDs {
            entries.removeValue(forKey: staleID)
        }
    }

    func detail(for id: DDEVProjectRecord.ID) -> DDEVProjectRecord? { entries[id]?.record }
    func isLoadingDetail(for id: DDEVProjectRecord.ID) -> Bool { entries[id]?.detail.isLoading ?? true }
    func detailError(for id: DDEVProjectRecord.ID) -> DDEVError? { entries[id]?.detail.error }
    func isRefreshingDetail(for id: DDEVProjectRecord.ID) -> Bool { entries[id]?.detail.isRefreshing ?? false }

    func fetchDetail(for id: DDEVProjectRecord.ID) async {
        guard let entry = entries[id] else { return }
        await entry.detail.fetch { [self] () async throws(DDEVError) in
            entry.record.apply(try await ddev.describe(id))
        }
    }

    /// Called when a project is deleted, so its now-meaningless describe-wave/snapshots don't
    /// linger for the moment before `fetchProjects()` drops the entry entirely. Not called on
    /// ordinary Project Detail window close - `fetchDetail(for:)` always re-fetches fresh on
    /// open regardless of what's cached, so evicting on close bought no freshness, only a
    /// guaranteed blank reload on every reopen. Deliberately excludes `xdebugStatus` - see
    /// `ProjectMaintaining`'s doc comment.
    func evict(for id: DDEVProjectRecord.ID) {
        guard let entry = entries[id] else { return }
        entry.detail = Loadable(emptyValue: ())
        entry.snapshots = Loadable(emptyValue: [])
        entry.record.describeWave = nil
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

    func setXdebug(enabled: Bool, for id: DDEVProjectRecord.ID, approot: String) async {
        await operationLock.performAction(.setXdebug(enabled), for: id, action: {
            () async throws(DDEVError) in try await ddev.setXdebug(enabled: enabled, approot: approot)
        }, refetch: {
            await self.fetchXdebugStatus(for: id, approot: approot)
        })
    }

    func xhguiEnabled(for id: DDEVProjectRecord.ID) -> Bool { entries[id]?.xhguiStatus.value ?? false }
    func isLoadingXHGuiStatus(for id: DDEVProjectRecord.ID) -> Bool { entries[id]?.xhguiStatus.isLoading ?? true }

    func fetchXHGuiStatus(for id: DDEVProjectRecord.ID, approot: String) async {
        guard let entry = entries[id] else { return }
        await entry.xhguiStatus.fetch { [self] () async throws(DDEVError) in
            try await ddev.xhguiStatus(approot: approot)
        }
    }

    func setXHGui(enabled: Bool, for id: DDEVProjectRecord.ID, approot: String) async {
        await operationLock.performAction(.setXHGui(enabled), for: id, action: {
            () async throws(DDEVError) in try await ddev.setXHGui(enabled: enabled, approot: approot)
        }, refetch: {
            await self.fetchXHGuiStatus(for: id, approot: approot)
        })
    }

    func xhprofEnabled(for id: DDEVProjectRecord.ID) -> Bool { entries[id]?.xhprofStatus.value ?? false }
    func isLoadingXhprofStatus(for id: DDEVProjectRecord.ID) -> Bool { entries[id]?.xhprofStatus.isLoading ?? true }

    func fetchXhprofStatus(for id: DDEVProjectRecord.ID, approot: String) async {
        guard let entry = entries[id] else { return }
        await entry.xhprofStatus.fetch { [self] () async throws(DDEVError) in
            try await ddev.xhprofStatus(approot: approot)
        }
    }

    func setXhprof(enabled: Bool, for id: DDEVProjectRecord.ID, approot: String) async {
        await operationLock.performAction(.setXhprof(enabled), for: id, action: {
            () async throws(DDEVError) in try await ddev.setXhprof(enabled: enabled, approot: approot)
        }, refetch: {
            await self.fetchXhprofStatus(for: id, approot: approot)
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

}
