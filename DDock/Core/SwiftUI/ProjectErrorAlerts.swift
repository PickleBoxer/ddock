import SwiftUI

/// Shared error-alert wiring for the launchers (`EditorLauncher`/`TerminalLauncher`) and DDEV
/// lifecycle-action failures.
extension View {
    func openInErrorAlert(_ error: Binding<LaunchError?>) -> some View {
        alert(
            "Couldn't Complete Action",
            isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } }),
            presenting: error.wrappedValue
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.localizedDescription)
        }
    }

    func ddevErrorAlert(_ error: DDEVError?, onDismiss: @escaping () -> Void) -> some View {
        alert(
            "Couldn't Complete Action",
            isPresented: Binding(get: { error != nil }, set: { if !$0 { onDismiss() } }),
            presenting: error
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.localizedDescription)
        }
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
