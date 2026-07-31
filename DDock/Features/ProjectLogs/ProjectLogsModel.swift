import Observation

/// Identity for the Project Logs `WindowGroup` (declared in `DDockApp`) - bundles everything a
/// fresh window needs, since `WindowGroup(for:)` only ever hands its content closure this one
/// value. Note: including `selectedService` means requesting a different service for an
/// already-open project's logs opens a second window rather than updating the first in place -
/// a minor behavior difference from the old `WindowRegistry`, which keyed purely by project name.
struct ProjectLogsRequest: Hashable, Codable {
    let projectName: String
    let services: [String]
    let selectedService: String
}

@Observable
@MainActor
final class ProjectLogsModel {
    let projectName: String
    /// Sorted service names to offer in the picker - decoded once, at window-open time, from
    /// `DDEVProjectDetail.services`; this window never re-fetches the project's service list
    /// itself.
    let services: [String]
    var selectedService: String
    var logText = ""
    // Starts true, not false - same reasoning as `ProjectDetailModel`: a freshly-created instance
    // is always about to fetch.
    var isLoading = true
    var error: DDEVServiceError?
    private let ddevService: DDEVService

    /// `ddev logs` returns its *entire* buffered history with no `--tail` at all (confirmed
    /// empirically - unbounded for a long-running project), so this is always passed explicitly.
    private let tailLineCount = 200

    init(projectName: String, services: [String], selectedService: String, ddevService: DDEVService) {
        self.projectName = projectName
        self.services = services
        self.selectedService = selectedService
        self.ddevService = ddevService
    }

    func fetchLogs() async {
        isLoading = true
        error = nil
        do {
            logText = try await ddevService.logs(projectName, service: selectedService, tail: tailLineCount)
        } catch {
            self.error = error
            logText = ""
        }
        isLoading = false
    }
}
