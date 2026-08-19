import Observation

/// A `Loadable<Value>` per key, created lazily on first access - the shared shape behind every
/// per-project cache (`ProjectStore`'s detail/snapshot/xdebug-status/share-provider slices,
/// `AddonStore`'s installed-add-ons slice), mirroring the keying `OperationTracker<ID>` already
/// does for pending/error state.
@Observable
@MainActor
final class KeyedLoadable<Key: Hashable, Value> {
    private var loadables: [Key: Loadable<Value>] = [:]
    private let emptyValue: Value

    init(emptyValue: Value) {
        self.emptyValue = emptyValue
    }

    func value(for key: Key) -> Value { loadable(for: key).value }
    func isLoading(for key: Key) -> Bool { loadable(for: key).isLoading }
    func error(for key: Key) -> DDEVError? { loadable(for: key).error }
    func isRefreshing(for key: Key) -> Bool { loadable(for: key).isRefreshing }

    func fetch(for key: Key, _ load: @escaping () async throws(DDEVError) -> Value) async {
        await loadable(for: key).fetch(load)
    }

    /// Called when a cache entry's owning window closes, so it doesn't grow unbounded as the user
    /// browses many keys over the app's lifetime.
    func evict(_ key: Key) {
        loadables.removeValue(forKey: key)
    }

    func hasLoadable(for key: Key) -> Bool {
        loadables[key] != nil
    }

    /// Reads without lazily creating a `Loadable` for `key`, unlike `value(for:)`/`isLoading(for:)`.
    /// Needed by any caller reading from a view body or a `Binding` getter mid
    /// view-graph-update - inserting into this `@Observable` dictionary from there is an
    /// AttributeGraph "setting value during update" crash, not just a style nit.
    func peekValue(for key: Key) -> Value? { loadables[key]?.value }
    func peekIsLoading(for key: Key) -> Bool? { loadables[key]?.isLoading }

    private func loadable(for key: Key) -> Loadable<Value> {
        if let existing = loadables[key] { return existing }
        let created = Loadable<Value>(emptyValue: emptyValue)
        loadables[key] = created
        return created
    }
}
