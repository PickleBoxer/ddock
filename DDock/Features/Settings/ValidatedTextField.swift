import SwiftUI

/// A `TextField` with an inline error caption shown beneath it when `isValid` is `false` - used by
/// the Global Config port/TLD fields, which stay free text (no enumerable value set exists for
/// them) but still gate Save on a format/range check (ADR-0014).
struct ValidatedTextField: View {
    let text: Binding<String>
    let isValid: Bool
    let errorText: String
    var width: CGFloat?

    var body: some View {
        VStack(alignment: .trailing, spacing: Theme.Spacing.xs) {
            TextField("", text: text)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: width)
            if !isValid {
                Text(errorText)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.error)
            }
        }
    }
}
