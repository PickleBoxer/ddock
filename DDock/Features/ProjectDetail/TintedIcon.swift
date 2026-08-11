import SwiftUI

/// Icon in a colored rounded square, matching System Settings' row/identity-card icon style.
/// Used by `ProjectDetailView`'s list rows (small) and its drill-down detail pages' top card
/// (large) - see `docs/project-detail.md`.
struct RowIcon: View {
    let systemImage: String
    let tint: Color
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.5, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: .rect(cornerRadius: size * 0.25))
    }
}
