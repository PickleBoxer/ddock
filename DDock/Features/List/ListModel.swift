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
    /// Tracks in-flight start/stop/restart calls and their errors, keyed by project.
    let operationTracker = OperationTracker<DDEVProject.ID>()
    private let ddevService: DDEVService

    /// Set by `AppDelegate`: lets a list-triggered lifecycle action refresh an open Project Detail window.
    var refreshProjectDetail: ((DDEVProject.ID) async -> Void)?

    init(ddevService: DDEVService) {
        self.ddevService = ddevService
    }

    func fetchProjects() async {
        await loadable.fetch { () async throws(DDEVServiceError) in
            try await ddevService.fetchProjects()
        }
    }

    func start(_ project: DDEVProject) async { await perform(.start, for: project) }
    func stop(_ project: DDEVProject) async { await perform(.stop, for: project) }
    func restart(_ project: DDEVProject) async { await perform(.restart, for: project) }

    private func perform(_ command: DDEVService.LifecycleCommand, for project: DDEVProject) async {
        await operationTracker.performAction(
            project.id,
            action: { () async throws(DDEVServiceError) in try await ddevService.perform(command, for: project.name) },
            refetch: { await fetchProjects() },
            notifyPeer: { await self.refreshProjectDetail?(project.id) }
        )
    }
}
