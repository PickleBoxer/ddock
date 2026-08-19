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
    var error: DDEVError? { loadable.error }
    var isRefreshing: Bool { loadable.isRefreshing }
    private let ddev: DDEV

    /// Without `--tail`, `ddev logs` returns its entire unbounded buffered history.
    private let tailLineCount = 200

    init(projectName: String, services: [String], selectedService: String, ddev: DDEV) {
        self.projectName = projectName
        self.services = services
        self.selectedService = selectedService
        self.ddev = ddev
    }

    func fetchLogs() async {
        await loadable.fetch { [self] () async throws(DDEVError) in
            try await ddev.logs(projectName, service: selectedService, tail: tailLineCount)
        }
    }
}
