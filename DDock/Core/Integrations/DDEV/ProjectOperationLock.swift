import Foundation

/// One mutating action a project can be locked for - covers lifecycle, database, maintenance, and
/// add-on actions alike, so a specific control can still ask "is *this* action the one currently
/// holding my project's lock" even though only one action total may be in flight per project
/// (ADR-0011). Read-only fetches (snapshots list, live Xdebug status, diagnostics) are deliberately
/// absent - they never participate in this lock at all.
nonisolated enum ProjectOperation: Hashable, Sendable {
    case lifecycle(DDEV.LifecycleCommand)
    case createSnapshot
    case restoreSnapshot(String)
    case deleteSnapshot(String)
    case exportDatabase
    case importDatabase
    case importFiles
    case setXdebug(Bool)
    case setXHGui(Bool)
    case setXhprof(Bool)
    case delete
    /// The associated value is the add-on source (`owner/repo`, a raw URL, or an installed
    /// manifest's own `repository`) - see `AddonRow.installSource`.
    case installAddon(String)
    case removeAddon(String)
    /// The Project Config page's batched Draft save (ticket 07, ADR-0013), including
    /// `share_default_provider` - one lock acquisition covers every changed field in a single
    /// `ddev config` invocation, not one per field.
    case setProjectConfig
}

extension ProjectOperation {
    /// Only the slow operations a user would plausibly switch away from before they finish get a
    /// completion notification - everything else (toggles, delete, config saves) already resolves
    /// fast enough that whichever window triggered it is still the one being watched.
    fileprivate func completionMessage(for id: DDEVProjectRecord.ID, succeeded: Bool) -> (title: String, body: String)? {
        switch self {
        case .lifecycle(.start):
            (id, succeeded ? "Project started." : "Failed to start.")
        case .lifecycle(.restart):
            (id, succeeded ? "Project restarted." : "Failed to restart.")
        case .lifecycle(.stop):
            (id, succeeded ? "Project stopped." : "Failed to stop.")
        case .createSnapshot, .restoreSnapshot:
            (id, succeeded ? "Snapshot finished." : "Snapshot failed.")
        case .exportDatabase:
            (id, succeeded ? "Database export finished." : "Database export failed.")
        case .importDatabase:
            (id, succeeded ? "Database import finished." : "Database import failed.")
        case .installAddon(let source):
            (id, succeeded ? "Installed \(source)." : "Failed to install \(source).")
        case .deleteSnapshot, .importFiles, .setXdebug, .setXHGui, .setXhprof,
             .delete, .removeAddon, .setProjectConfig:
            nil
        }
    }
}

/// Identifies one of `ProjectStore`'s two read-only database diagnostics, purely to key its own
/// busy/message tracking for them - deliberately not a `ProjectOperation` case, since ADR-0011 is
/// explicit that read-only fetches never participate in `ProjectOperationLock` at all.
nonisolated enum DatabaseDiagnostic: Hashable, Sendable {
    case checkDatabaseMatch
    case volumeDatabaseVersion
}

/// One lock per project (ADR-0011), covering every mutating action against it, plus a system-wide
/// lock for actions with no single project as their target (`poweroff`/`clean --all`/
/// `delete-all-images`/global config writes). A second mutating call for an already-locked project
/// - or a system-wide call while any project is locked, or vice versa - is rejected outright, never
/// queued, and surfaced as a visible error rather than a silent no-op. Shared by `ProjectStore`,
/// `AddonStore`, and Settings' Maintenance/Global panes - injected once from
/// `Container`, so a lock acquired through any of them is visible to all.
@Observable
@MainActor
final class ProjectOperationLock {
    private(set) var lockedProjects: [DDEVProjectRecord.ID: ProjectOperation] = [:]
    private(set) var errors: [DDEVProjectRecord.ID: DDEVError] = [:]
    private(set) var isSystemWideLocked = false
    private(set) var systemWideError: DDEVError?

    private static let projectBusyMessage = "Another operation is already in progress for this project."
    private static let systemWideBusyMessage = "A system-wide operation is already in progress."
    private static let projectBlockedBySystemWideMessage = "A system-wide operation is in progress - try again once it finishes."

    /// Picked arbitrarily - only one alert shows at a time. Mirrors `OperationTracker.anyError`.
    var anyError: (id: DDEVProjectRecord.ID, error: DDEVError)? {
        errors.first.map { (id: $0.key, error: $0.value) }
    }

    func isLocked(_ id: DDEVProjectRecord.ID) -> Bool { lockedProjects[id] != nil }
    func currentOperation(for id: DDEVProjectRecord.ID) -> ProjectOperation? { lockedProjects[id] }
    func error(for id: DDEVProjectRecord.ID) -> DDEVError? { errors[id] }
    func clearError(for id: DDEVProjectRecord.ID) { errors[id] = nil }

    /// Runs `action` against `id`'s lock. Rejected outright - `action` never runs - if `id` is
    /// already locked or a system-wide operation is in flight. Returns whether `action` actually
    /// ran, so `performAction` can tell a real completion apart from an outright rejection (which
    /// already surfaces synchronously through the usual error alert, and returns near-instantly -
    /// not the kind of "finished while you weren't watching" a completion notification is for).
    @discardableResult
    func run(_ operation: ProjectOperation, for id: DDEVProjectRecord.ID, action: () async throws(DDEVError) -> Void) async -> Bool {
        guard lockedProjects[id] == nil else {
            errors[id] = .commandFailed(message: Self.projectBusyMessage)
            return false
        }
        guard !isSystemWideLocked else {
            errors[id] = .commandFailed(message: Self.projectBlockedBySystemWideMessage)
            return false
        }
        lockedProjects[id] = operation
        errors[id] = nil
        defer { lockedProjects[id] = nil }
        do {
            try await action()
        } catch {
            errors[id] = error
        }
        return true
    }

    /// On success, re-fetches so every observer ends up fresh - mirrors `OperationTracker.performAction`.
    func performAction(
        _ operation: ProjectOperation, for id: DDEVProjectRecord.ID,
        action: () async throws(DDEVError) -> Void, refetch: () async -> Void
    ) async {
        let ran = await run(operation, for: id, action: action)
        let succeeded = error(for: id) == nil
        if succeeded {
            await refetch()
        }
        if ran, let message = operation.completionMessage(for: id, succeeded: succeeded) {
            await CompletionNotifier.notify(title: message.title, body: message.body)
        }
    }

    /// Runs a system-wide action (`poweroff`/`clean --all`/`delete-all-images`/global config
    /// writes). Rejected outright if a system-wide action is already in flight or any project is
    /// currently locked.
    func runSystemWide(action: () async throws(DDEVError) -> Void) async {
        guard !isSystemWideLocked else {
            systemWideError = .commandFailed(message: Self.systemWideBusyMessage)
            return
        }
        guard lockedProjects.isEmpty else {
            systemWideError = .commandFailed(message: Self.projectBusyMessage)
            return
        }
        isSystemWideLocked = true
        systemWideError = nil
        defer { isSystemWideLocked = false }
        do {
            try await action()
        } catch {
            systemWideError = error
        }
    }
}
