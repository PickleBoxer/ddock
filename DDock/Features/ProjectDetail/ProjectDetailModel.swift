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
    /// Tracks an in-flight start/stop/restart and its error, keyed by `projectName`.
    let operationTracker = OperationTracker<String>()
    private let ddevService: DDEVService

    /// Set by `AppDelegate`: lets a detail-triggered lifecycle action refresh the shared `ListModel`.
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

    func start() async { await perform(.start) }
    func stop() async { await perform(.stop) }
    func restart() async { await perform(.restart) }

    private func perform(_ command: DDEVService.LifecycleCommand) async {
        await operationTracker.performAction(
            projectName,
            action: { () async throws(DDEVServiceError) in try await ddevService.perform(command, for: projectName) },
            refetch: { await fetchDetail() },
            notifyPeer: { await self.refreshProjectList?() }
        )
    }
}
