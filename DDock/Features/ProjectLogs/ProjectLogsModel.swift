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
    private let loadable = Loadable<String>(emptyValue: "")
    var logText: String { loadable.value }
    var isLoading: Bool { loadable.isLoading }
    var error: DDEVServiceError? { loadable.error }
    var isRefreshing: Bool { loadable.isRefreshing }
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
        await loadable.fetch { () async throws(DDEVServiceError) in
            try await ddevService.logs(projectName, service: selectedService, tail: tailLineCount)
        }
    }
}
