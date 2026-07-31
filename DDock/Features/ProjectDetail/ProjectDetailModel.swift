import Foundation
import Observation

@Observable
@MainActor
final class ProjectDetailModel {
    let projectName: String
    var detail: DDEVProjectDetail?
    // Starts true, not false: a freshly-created instance is always about to fetch. Starting false
    // left a gap - not loading, no error, no detail - that matched none of the view's render
    // branches until .task ran, rendering blank in the meantime.
    var isLoading = true
    var error: DDEVServiceError?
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
        isLoading = true
        error = nil
        do {
            detail = try await ddevService.describe(projectName)
        } catch {
            self.error = error
            detail = nil
        }
        isLoading = false
    }

    func start() async {
        await performAction { () async throws(DDEVServiceError) in
            try await ddevService.start(projectName)
        }
    }

    func stop() async {
        await performAction { () async throws(DDEVServiceError) in
            try await ddevService.stop(projectName)
        }
    }

    func restart() async {
        await performAction { () async throws(DDEVServiceError) in
            try await ddevService.restart(projectName)
        }
    }

    private func performAction(_ action: () async throws(DDEVServiceError) -> Void) async {
        await operationTracker.run(projectName, action)
        if operationTracker.error(for: projectName) == nil {
            await fetchDetail()
            await refreshProjectList?()
        }
    }
}
