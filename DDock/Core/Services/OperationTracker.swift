import Observation

/// Tracks in-flight operations by id and each one's most recent failure - shared by `ListModel`
/// and `ProjectDetailModel` so a start/stop/restart in progress on one project never clobbers
/// another's error, since these genuinely run in parallel off the main actor.
@Observable
@MainActor
final class OperationTracker<ID: Hashable> {
    private(set) var pendingIDs: Set<ID> = []
    private(set) var errors: [ID: DDEVServiceError] = [:]

    /// Any one in-flight failure to surface - picked arbitrarily since only one alert shows at a
    /// time; a second failure surfaces once the first is dismissed.
    var anyError: (id: ID, error: DDEVServiceError)? {
        errors.first.map { (id: $0.key, error: $0.value) }
    }

    func isPending(_ id: ID) -> Bool {
        pendingIDs.contains(id)
    }

    func error(for id: ID) -> DDEVServiceError? {
        errors[id]
    }

    func clearError(for id: ID) {
        errors[id] = nil
    }

    func run(_ id: ID, _ action: () async throws(DDEVServiceError) -> Void) async {
        pendingIDs.insert(id)
        errors[id] = nil
        defer { pendingIDs.remove(id) }
        do {
            try await action()
        } catch {
            errors[id] = error
        }
    }

    /// Runs `action` under `id`, then - only on success - re-fetches and notifies the paired
    /// model, so a lifecycle action's list/detail views both end up showing fresh state. Shared
    /// by `ListModel` and `ProjectDetailModel`'s `start`/`stop`/`restart`, which each
    /// hand-duplicated this orchestration before this existed.
    func performAction(
        _ id: ID,
        action: () async throws(DDEVServiceError) -> Void,
        refetch: () async -> Void,
        notifyPeer: (() async -> Void)?
    ) async {
        await run(id, action)
        if error(for: id) == nil {
            await refetch()
            await notifyPeer?()
        }
    }
}
