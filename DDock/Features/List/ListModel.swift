import Foundation
import Observation

@Observable
@MainActor
final class ListModel {
    var projects: [DDEVProject] = []
    var isLoading = false
    var errorMessage: String?

    func fetchProjects() async {
        isLoading = true
        errorMessage = nil
        do {
            projects = try await DDEVService.fetchProjects()
        } catch {
            errorMessage = error.localizedDescription
            projects = []
        }
        isLoading = false
    }
}
