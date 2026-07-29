import Observation

@Observable
@MainActor
final class ListModel {
    var projects: [DDEVProject] = []
    var isLoading = false
    var error: DDEVServiceError?
    private var hasLoadedOnce = false

    func fetchProjects() async {
        if !hasLoadedOnce {
            isLoading = true
        }
        do {
            projects = try await DDEVService.fetchProjects()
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
