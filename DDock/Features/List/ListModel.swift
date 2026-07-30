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
    private var hasLoadedOnce = false
    private let ddevService: DDEVService

    init(ddevService: DDEVService) {
        self.ddevService = ddevService
    }

    func fetchProjects() async {
        if !hasLoadedOnce {
            isLoading = true
        }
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
    }
}
