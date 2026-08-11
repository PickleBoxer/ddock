import Observation

/// Tracks in-flight operations by id and each one's most recent failure.
@Observable
@MainActor
final class OperationTracker<ID: Hashable> {
    private(set) var pendingIDs: Set<ID> = []
    private(set) var errors: [ID: DDEVServiceError] = [:]

    /// Picked arbitrarily - only one alert shows at a time.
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

    /// On success, re-fetches and notifies the paired model so both views end up fresh.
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
