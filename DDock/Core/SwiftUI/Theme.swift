import SwiftUI

/// DDock's shared spacing, radii, color, type, and glass values.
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

    /// Aliases existing system roles - no custom brand palette.
    enum Colors {
        static let success = Color.green
        static let error = Color.red
        static let caution = Color.orange
        static let cardBackground = Color(.controlBackgroundColor)
    }

    /// System text styles only, so Dynamic Type keeps working.
    enum Typography {
        static let title = Font.title2
        static let body = Font.body
        static let caption = Font.caption
        static let badge = Font.caption2.monospaced().weight(.bold)
    }
}

extension View {
    /// For floating controls (selection pills, badges), not a whole-window background.
    func themedGlass(_ style: Glass = .regular, cornerRadius: CGFloat = Theme.Radius.md) -> some View {
        glassEffect(style, in: .rect(cornerRadius: cornerRadius))
    }
}
