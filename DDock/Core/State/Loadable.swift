import Observation

/// Stale-while-revalidate fetch state: shows last-known data while refetching, only surfaces an
/// error on first load.
@Observable
@MainActor
final class Loadable<Value> {
    private(set) var value: Value
    private(set) var isLoading = true
    private(set) var error: DDEVServiceError?
    /// True for any in-flight fetch, including background refreshes - unlike `isLoading`.
    private(set) var isRefreshing = false
    private var hasLoadedOnce = false
    private let emptyValue: Value

    init(emptyValue: Value) {
        self.value = emptyValue
        self.emptyValue = emptyValue
    }

    func fetch(_ load: () async throws(DDEVServiceError) -> Value) async {
        if !hasLoadedOnce { isLoading = true }
        isRefreshing = true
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
        isLoading = false
        isRefreshing = false
    }
}
