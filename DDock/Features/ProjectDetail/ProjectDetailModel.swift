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
    /// Whether a start/stop/restart is currently in flight for this project.
    var isPerformingAction = false
    var actionError: DDEVServiceError?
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
        await performAction { try await ddevService.start(projectName) }
    }

    func stop() async {
        await performAction { try await ddevService.stop(projectName) }
    }

    func restart() async {
        await performAction { try await ddevService.restart(projectName) }
    }

    private func performAction(_ action: () async throws -> Void) async {
        isPerformingAction = true
        defer { isPerformingAction = false }
        do {
            try await action()
            await fetchDetail()
            await refreshProjectList?()
        } catch let ddevError as DDEVServiceError {
            actionError = ddevError
        } catch {
            actionError = .commandFailed(message: error.localizedDescription)
        }
    }
}
