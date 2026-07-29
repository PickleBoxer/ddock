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

    init(projectName: String) {
        self.projectName = projectName
    }

    func fetchDetail() async {
        isLoading = true
        error = nil
        do {
            detail = try await DDEVService.describe(projectName)
        } catch {
            self.error = error
            detail = nil
        }
        isLoading = false
    }
}
