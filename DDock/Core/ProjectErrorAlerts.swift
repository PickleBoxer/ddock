import SwiftUI

/// Shared error-alert wiring for `OpenInService` and DDEV lifecycle-action failures - `ListView`,
/// `ProjectsStatusView`, `ProjectDetailView`, and `DatabaseLauncherButtons` each independently
/// reimplemented both of these `.alert` blocks before this existed.
extension View {
    func openInErrorAlert(_ error: Binding<OpenInServiceError?>) -> some View {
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

    /// `onDismiss` clears whichever id `error` came from - callers pass either a fixed id
    /// (`ProjectDetailView`, scoped to its one project) or one resolved from `anyError?.id`
    /// (`ListView`/`ProjectsStatusView`), since `OperationTracker` tracks per-id errors rather
    /// than a single optional.
    func ddevServiceErrorAlert(_ error: DDEVServiceError?, onDismiss: @escaping () -> Void) -> some View {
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
}

extension Binding where Value == OpenInServiceError? {
    /// Runs an `OpenInService` call, capturing any failure into this binding - collapses the
    /// try/catch every call site otherwise needs.
    func capturingError(_ action: () throws(OpenInServiceError) -> Void) {
        do {
            try action()
        } catch {
            wrappedValue = error
        }
    }
}
