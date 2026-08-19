import SwiftUI

extension Binding {
    /// Maps an `Optional`-valued binding to the `isPresented: Bool` binding every
    /// alert/`confirmationDialog` call site needs, resetting the source back to `nil` on dismiss -
    /// the "optional → isPresented" idiom every one of them otherwise hand-rebuilt.
    func isPresented<Wrapped>() -> Binding<Bool> where Value == Wrapped? {
        Binding<Bool>(
            get: { wrappedValue != nil },
            set: { if !$0 { wrappedValue = nil } }
        )
    }
}
