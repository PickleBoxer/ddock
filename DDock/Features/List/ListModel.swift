import Foundation
import Observation

@Observable
@MainActor
final class ListModel {
    var projects: [DDEVProject] = []
    // Starts true, not false: this instance is constructed at app launch, well before its first
    // fetch is triggered (menuWillOpen/showProjectList) - starting false let the menu/window's
    // first render land in the "no projects" branch for the brief gap before that fetch's
    // `isLoading = true` took effect, showing it before the spinner instead of after.
    var isLoading = true
    var error: DDEVServiceError?
    /// Set while any `fetchProjects()` is in flight, including a background refresh - unlike
    /// `isLoading` (only true pre-first-load), this drives the toolbar Refresh button's spinner
    /// without blanking the list. See `ProjectDetailModel.isRefreshing` for the same pattern.
    var isRefreshing = false
    /// Tracks in-flight start/stop/restart calls and their per-project errors - `ListView` shows
    /// a spinner in place of the status icon for pending rows. See `OperationTracker`.
    let operationTracker = OperationTracker<DDEVProject.ID>()
    private var hasLoadedOnce = false
    private let ddevService: DDEVService

    /// Set by `AppDelegate` after construction - lets a list-triggered lifecycle action also
    /// refresh an already-open Project Detail window for the same project, so both stay in sync
    /// (two-way refresh; see `.scratch/ddev-lifecycle-actions/issues/03-start-stop-restart-ux.md`).
    var refreshProjectDetail: ((DDEVProject.ID) async -> Void)?

    init(ddevService: DDEVService) {
        self.ddevService = ddevService
    }

    func fetchProjects() async {
        if !hasLoadedOnce {
            isLoading = true
        }
        isRefreshing = true
        do {
            projects = try await ddevService.fetchProjects()
            error = nil
            hasLoadedOnce = true
        } catch {
            // Only surface the error on a genuinely first load - a background refresh fails silently.
            if !hasLoadedOnce {
                self.error = error
                projects = []
            }
        }
        isLoading = false
        isRefreshing = false
    }

    func start(_ project: DDEVProject) async {
        await performAction(project) { () async throws(DDEVServiceError) in
            try await ddevService.start(project.name)
        }
    }

    func stop(_ project: DDEVProject) async {
        await performAction(project) { () async throws(DDEVServiceError) in
            try await ddevService.stop(project.name)
        }
    }

    func restart(_ project: DDEVProject) async {
        await performAction(project) { () async throws(DDEVServiceError) in
            try await ddevService.restart(project.name)
        }
    }

    private func performAction(
        _ project: DDEVProject, _ action: () async throws(DDEVServiceError) -> Void
    ) async {
        await operationTracker.run(project.id, action)
        if operationTracker.error(for: project.id) == nil {
            await fetchProjects()
            await refreshProjectDetail?(project.id)
        }
    }
}
