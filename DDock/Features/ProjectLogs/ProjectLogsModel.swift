import Observation

/// Project Logs `WindowGroup` identity - including `selectedService` means another service opens a second window.
struct ProjectLogsRequest: Hashable, Codable {
    let projectName: String
    let services: [String]
    let selectedService: String
}

@Observable
@MainActor
final class ProjectLogsModel {
    let projectName: String
    /// Fixed at window-open time; this window never re-fetches the project's service list.
    let services: [String]
    var selectedService: String
    private let loadable = Loadable<String>(emptyValue: "")
    var logText: String { loadable.value }
    var isLoading: Bool { loadable.isLoading }
    var error: DDEVServiceError? { loadable.error }
    var isRefreshing: Bool { loadable.isRefreshing }
    private let ddevService: DDEVService

    /// Without `--tail`, `ddev logs` returns its entire unbounded buffered history.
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
