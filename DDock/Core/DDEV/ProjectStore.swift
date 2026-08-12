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
    var error: DDEVServiceError? { projectsLoadable.error }
    var isRefreshing: Bool { projectsLoadable.isRefreshing }

    private var detailLoadables: [DDEVProject.ID: Loadable<DDEVProjectDetail?>] = [:]
    /// Tracks in-flight start/stop/restart calls and their errors, keyed by project - shared across
    /// every window showing that project, so a pending action is never invisible to one of them.
    let operationTracker = OperationTracker<DDEVProject.ID>()
    private let ddevService: DDEVService

    init(ddevService: DDEVService) {
        self.ddevService = ddevService
    }

    func fetchProjects() async {
        await projectsLoadable.fetch { () async throws(DDEVServiceError) in
            try await ddevService.fetchProjects()
        }
    }

    func detail(for id: DDEVProject.ID) -> DDEVProjectDetail? { detailLoadable(for: id).value }
    func isLoadingDetail(for id: DDEVProject.ID) -> Bool { detailLoadable(for: id).isLoading }
    func detailError(for id: DDEVProject.ID) -> DDEVServiceError? { detailLoadable(for: id).error }
    func isRefreshingDetail(for id: DDEVProject.ID) -> Bool { detailLoadable(for: id).isRefreshing }

    func fetchDetail(for id: DDEVProject.ID) async {
        await detailLoadable(for: id).fetch { () async throws(DDEVServiceError) in
            try await ddevService.describe(id)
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
        await ddevService.launchGUIClient(command, at: approot)
    }

    /// Used by Finder Sync's "info" action, which may run before any window has fetched the list.
    func project(withApproot approot: String) async -> DDEVProject? {
        await fetchProjects()
        return projects.first { $0.approot == approot }
    }

    private func perform(_ command: DDEVService.LifecycleCommand, for id: DDEVProject.ID) async {
        await operationTracker.performAction(id, action: {
            () async throws(DDEVServiceError) in try await ddevService.perform(command, for: id)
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
}
