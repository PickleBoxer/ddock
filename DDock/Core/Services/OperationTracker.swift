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
}
