import Observation

/// Stale-while-revalidate fetch state: shows last-known data while refetching, only surfaces an
/// error on first load.
@Observable
@MainActor
final class Loadable<Value> {
    private(set) var value: Value
    private(set) var isLoading = true
    private(set) var error: DDEVError?
    /// True for any in-flight fetch, including background refreshes - unlike `isLoading`.
    private(set) var isRefreshing = false
    private var hasLoadedOnce = false
    /// True once `fetch` has been called at least once, regardless of outcome - unlike
    /// `hasLoadedOnce`, this doesn't require that call to have *succeeded*.
    private(set) var hasBeenRequested = false
    private let emptyValue: Value
    /// Coalesces concurrent triggers (initial `.task`, activation refresh, manual refresh button)
    /// on the same `Loadable` into one in-flight fetch, so a late-arriving caller shares the
    /// already-running result instead of racing it with a second, independently-timed one.
    private var inFlightTask: Task<Void, Never>?

    init(emptyValue: Value) {
        self.value = emptyValue
        self.emptyValue = emptyValue
    }

    func fetch(_ load: @escaping () async throws(DDEVError) -> Value) async {
        hasBeenRequested = true
        if let inFlightTask {
            await inFlightTask.value
            return
        }

        if !hasLoadedOnce { isLoading = true }
        isRefreshing = true

        let task = Task { await self.performFetch(load) }
        inFlightTask = task
        await task.value
        inFlightTask = nil
        isLoading = false
        isRefreshing = false
    }

    private func performFetch(_ load: () async throws(DDEVError) -> Value) async {
        do {
            value = try await load()
            error = nil
            hasLoadedOnce = true
        } catch {
            if !hasLoadedOnce {
                self.error = error
                value = emptyValue
            }
        }
    }
}
