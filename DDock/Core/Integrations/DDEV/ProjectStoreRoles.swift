import Foundation

/// `ProjectStore`'s list-loading slice: the project list, its load state, and how to refresh it.
/// Callers that only render or refresh the list depend on this, not the whole store.
@MainActor
protocol ProjectListing: AnyObject {
    var projects: [DDEVProject] { get }
    var isLoading: Bool { get }
    var error: DDEVError? { get }
    var isRefreshing: Bool { get }
    func fetchProjects() async
}

/// `ProjectStore`'s per-project detail-cache slice.
@MainActor
protocol ProjectDetailCaching: AnyObject {
    func detail(for id: DDEVProject.ID) -> DDEVProjectDetail?
    func isLoadingDetail(for id: DDEVProject.ID) -> Bool
    func detailError(for id: DDEVProject.ID) -> DDEVError?
    func isRefreshingDetail(for id: DDEVProject.ID) -> Bool
    func fetchDetail(for id: DDEVProject.ID) async
    func evictDetail(for id: DDEVProject.ID)
}

/// `ProjectStore`'s lifecycle-orchestration slice: start/stop/restart, their shared pending/error
/// tracking, and handing off to a project's GUI client.
@MainActor
protocol ProjectLifecycleControlling: AnyObject {
    var operationTracker: OperationTracker<DDEVProject.ID> { get }
    func start(for id: DDEVProject.ID) async
    func stop(for id: DDEVProject.ID) async
    func restart(for id: DDEVProject.ID) async
    func launchGUIClient(_ command: String, at approot: String) async
}

extension ProjectStore: ProjectListing, ProjectDetailCaching, ProjectLifecycleControlling {}
