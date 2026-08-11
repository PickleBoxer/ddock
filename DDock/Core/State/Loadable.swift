import Observation

/// Stale-while-revalidate fetch state: shows last-known data while refetching, and only surfaces
/// an error on a genuinely first load - a background refresh fails silently, keeping whatever's
/// already showing. Shared by `ListModel` and `ProjectDetailModel`, which each hand-duplicated
/// this policy before this existed.
@Observable
@MainActor
final class Loadable<Value> {
    private(set) var value: Value
    // Starts true, not false: a freshly-created instance is always about to fetch - starting
    // false leaves a gap (not loading, no error, no value) matching none of a view's render
    // branches until the first fetch's `isLoading = true` takes effect.
    private(set) var isLoading = true
    private(set) var error: DDEVServiceError?
    /// Set while any `fetch` is in flight, including a background refresh - unlike `isLoading`
    /// (only true pre-first-load), this drives a manual-refresh button's spinner without
    /// blanking the view.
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
