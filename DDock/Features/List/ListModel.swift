import Observation

@Observable
@MainActor
final class ListModel {
    var projects: [DDEVProject] = []
    var isLoading = false
    var error: DDEVServiceError?

    func fetchProjects() async {
        isLoading = true
        error = nil
        do {
            projects = try await DDEVService.fetchProjects()
        } catch {
            self.error = error
            projects = []
        }
        isLoading = false
    }
}
