import Foundation
import Observation

@Observable
@MainActor
final class ProjectDetailModel {
    let projectName: String
    private let loadable = Loadable<DDEVProjectDetail?>(emptyValue: nil)
    var detail: DDEVProjectDetail? { loadable.value }
    var isLoading: Bool { loadable.isLoading }
    var error: DDEVServiceError? { loadable.error }
    var isRefreshing: Bool { loadable.isRefreshing }
    /// Tracks a start/stop/restart in flight for this project and its error, keyed by
    /// `projectName` (the only id this model ever uses). See `OperationTracker`.
    let operationTracker = OperationTracker<String>()
    private let ddevService: DDEVService

    /// Set by `AppDelegate` after construction - lets a detail-triggered lifecycle action also
    /// refresh the shared `ListModel`, so the list window/menu-bar preview stay in sync
    /// (two-way refresh; see `.scratch/ddev-lifecycle-actions/issues/03-start-stop-restart-ux.md`).
    var refreshProjectList: (() async -> Void)?

    init(projectName: String, ddevService: DDEVService) {
        self.projectName = projectName
        self.ddevService = ddevService
    }

    func fetchDetail() async {
        await loadable.fetch { () async throws(DDEVServiceError) in
            try await ddevService.describe(projectName)
        }
    }

    func start() async {
        await operationTracker.performAction(
            projectName,
            action: { () async throws(DDEVServiceError) in try await ddevService.start(projectName) },
            refetch: { await fetchDetail() },
            notifyPeer: { await self.refreshProjectList?() }
        )
    }

    func stop() async {
        await operationTracker.performAction(
            projectName,
            action: { () async throws(DDEVServiceError) in try await ddevService.stop(projectName) },
            refetch: { await fetchDetail() },
            notifyPeer: { await self.refreshProjectList?() }
        )
    }

    func restart() async {
        await operationTracker.performAction(
            projectName,
            action: { () async throws(DDEVServiceError) in try await ddevService.restart(projectName) },
            refetch: { await fetchDetail() },
            notifyPeer: { await self.refreshProjectList?() }
        )
    }
}
