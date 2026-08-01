import SwiftUI

/// DDock's shared visual language - one place every Scene draws spacing, radii, color, type, and
/// glass from, instead of each view inventing its own. See `docs/ui.md`.
enum Theme {
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 14
        static let lg: CGFloat = 20
    }

    enum Radius {
        static let sm: CGFloat = 2
        static let md: CGFloat = 4
        static let lg: CGFloat = 8
    }

    /// Only aliases roles already in use elsewhere in the app - no new brand palette, so Liquid
    /// Glass keeps showing system color through rather than a custom tint.
    enum Colors {
        static let success = Color.green
        static let error = Color.red
        static let cardBackground = Color(.controlBackgroundColor)
    }

    enum Materials {
        /// The real window background material, applied via `.containerBackground(_:for: .window)`
        /// - not `.glassEffect()`, which only paints a control-sized glass layer over an otherwise
        /// opaque window. `containerBackground` sets the `NSWindow`'s actual background, the same
        /// mechanism system chrome (bars, sidebars) uses, so it dims on deactivation like they do.
        static let window = Material.ultraThin
    }

    /// Built only on system text styles, never `Font.system(size:)`, so Dynamic Type keeps working.
    enum Typography {
        static let title = Font.title2
        static let body = Font.body
        static let caption = Font.caption
        static let badge = Font.caption2.monospaced().weight(.bold)
    }
}

extension View {
    /// For floating controls only (selection pills, badges) - a shape-anchored glass layer over
    /// content, not a substitute for a window's own background. See `Theme.Materials.window` for
    /// that.
    func themedGlass(_ style: Glass = .regular, cornerRadius: CGFloat = Theme.Radius.md) -> some View {
        glassEffect(style, in: .rect(cornerRadius: cornerRadius))
    }
}
