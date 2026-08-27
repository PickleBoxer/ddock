import SwiftUI

/// Shared error-alert wiring for the launchers (`EditorLauncher`/`TerminalLauncher`) and DDEV
/// lifecycle-action failures.
extension View {
    /// The "Couldn't Complete Action" alert shell shared by every DDEV/launcher error surface -
    /// shows `error`'s description behind a single OK button.
    private func actionFailedAlert<E: Error>(_ error: E?, isPresented: Binding<Bool>) -> some View {
        alert(
            "Couldn't Complete Action",
            isPresented: isPresented,
            presenting: error
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.localizedDescription)
        }
    }

    func openInErrorAlert(_ error: Binding<LaunchError?>) -> some View {
        actionFailedAlert(error.wrappedValue, isPresented: error.isPresented())
    }

    func ddevErrorAlert(_ error: DDEVError?, onDismiss: @escaping () -> Void) -> some View {
        actionFailedAlert(error, isPresented: Binding(get: { error != nil }, set: { if !$0 { onDismiss() } }))
    }

    /// Shows a tracker's most recent failure and clears it on dismiss - one accessor in place of
    /// each caller re-deriving `anyError`'s unwrap-and-clear ceremony by hand.
    func operationErrorAlert<ID: Hashable>(_ tracker: OperationTracker<ID>) -> some View {
        ddevErrorAlert(tracker.anyError?.error) {
            if let id = tracker.anyError?.id {
                tracker.clearError(for: id)
            }
        }
    }

    /// Same as ``operationErrorAlert(_:)``, scoped to one id rather than the tracker's arbitrary pick.
    func operationErrorAlert<ID: Hashable>(_ tracker: OperationTracker<ID>, for id: ID) -> some View {
        ddevErrorAlert(tracker.error(for: id)) {
            tracker.clearError(for: id)
        }
    }

    /// Same shape as the `OperationTracker` overload above, for `ProjectOperationLock` (ADR-0011) -
    /// a rejection (project/system-wide busy) surfaces through this exact same path as any other
    /// action failure.
    func operationErrorAlert(_ lock: ProjectOperationLock) -> some View {
        ddevErrorAlert(lock.anyError?.error) {
            if let id = lock.anyError?.id {
                lock.clearError(for: id)
            }
        }
    }

    /// Same as ``operationErrorAlert(_:)-(ProjectOperationLock)``, scoped to one project rather
    /// than the lock's arbitrary pick.
    func operationErrorAlert(_ lock: ProjectOperationLock, for id: DDEVProjectRecord.ID) -> some View {
        ddevErrorAlert(lock.error(for: id)) {
            lock.clearError(for: id)
        }
    }

    /// Same as ``operationErrorAlert(_:for:)-(ProjectOperationLock,DDEVProjectRecord.ID)``, for a
    /// not-yet-selected project - shows nothing while `id` is `nil` rather than requiring the
    /// caller to branch on it (e.g. the Add-ons window before any project is picked).
    func operationErrorAlert(_ lock: ProjectOperationLock, for id: DDEVProjectRecord.ID?) -> some View {
        ddevErrorAlert(id.flatMap { lock.error(for: $0) }) {
            if let id { lock.clearError(for: id) }
        }
    }
}

extension Binding where Value == LaunchError? {
    /// Runs an `EditorLauncher`/`TerminalLauncher` call, capturing any failure into this binding.
    func capturingError(_ action: () async throws(LaunchError) -> Void) async {
        do {
            try await action()
        } catch {
            wrappedValue = error
        }
    }
}
