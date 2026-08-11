import Foundation
import Observation

@Observable
@MainActor
final class ListModel {
    private let loadable = Loadable<[DDEVProject]>(emptyValue: [])
    var projects: [DDEVProject] { loadable.value }
    var isLoading: Bool { loadable.isLoading }
    var error: DDEVServiceError? { loadable.error }
    var isRefreshing: Bool { loadable.isRefreshing }
    /// Tracks in-flight start/stop/restart calls and their per-project errors - `ListView` shows
    /// a spinner in place of the status icon for pending rows. See `OperationTracker`.
    let operationTracker = OperationTracker<DDEVProject.ID>()
    private let ddevService: DDEVService

    /// Set by `AppDelegate` after construction - lets a list-triggered lifecycle action also
    /// refresh an already-open Project Detail window for the same project, so both stay in sync
    /// (two-way refresh; see `.scratch/ddev-lifecycle-actions/issues/03-start-stop-restart-ux.md`).
    var refreshProjectDetail: ((DDEVProject.ID) async -> Void)?

    init(ddevService: DDEVService) {
        self.ddevService = ddevService
    }

    func fetchProjects() async {
        await loadable.fetch { () async throws(DDEVServiceError) in
            try await ddevService.fetchProjects()
        }
    }

    func start(_ project: DDEVProject) async {
        await operationTracker.performAction(
            project.id,
            action: { () async throws(DDEVServiceError) in try await ddevService.start(project.name) },
            refetch: { await fetchProjects() },
            notifyPeer: { await self.refreshProjectDetail?(project.id) }
        )
    }

    func stop(_ project: DDEVProject) async {
        await operationTracker.performAction(
            project.id,
            action: { () async throws(DDEVServiceError) in try await ddevService.stop(project.name) },
            refetch: { await fetchProjects() },
            notifyPeer: { await self.refreshProjectDetail?(project.id) }
        )
    }

    func restart(_ project: DDEVProject) async {
        await operationTracker.performAction(
            project.id,
            action: { () async throws(DDEVServiceError) in try await ddevService.restart(project.name) },
            refetch: { await fetchProjects() },
            notifyPeer: { await self.refreshProjectDetail?(project.id) }
        )
    }
}
