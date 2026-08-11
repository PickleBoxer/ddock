import SwiftUI

/// Shared error-alert wiring for `OpenInService` and DDEV lifecycle-action failures.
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
    /// Runs an `OpenInService` call, capturing any failure into this binding.
    func capturingError(_ action: () throws(OpenInServiceError) -> Void) {
        do {
            try action()
        } catch {
            wrappedValue = error
        }
    }
}
