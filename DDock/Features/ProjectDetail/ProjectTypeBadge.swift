import AppKit
import SwiftUI

/// Project type logo, falling back to the type name when no `logo-<type>` asset exists. Bundled
/// logos are wordmarks, so the frame constrains height only and lets width follow the aspect ratio.
/// Shared across `List`, `ListMenuBarView`, and `ProjectDetailView`.
struct ProjectTypeBadge: View {
    enum Size {
        case compact
        case header
        case large

        fileprivate var logoHeight: CGFloat {
            switch self {
            case .compact: 18
            case .header: 28
            case .large: 64
            }
        }

        fileprivate var maxLogoWidth: CGFloat {
            switch self {
            case .compact: 60
            case .header: 100
            case .large: 160
            }
        }

        fileprivate var fallbackPadding: (h: CGFloat, v: CGFloat) {
            switch self {
            case .compact: (Theme.Spacing.xs, 2)
            case .header: (Theme.Spacing.sm, 6)
            case .large: (Theme.Spacing.md, 10)
            }
        }

        fileprivate var fallbackCornerRadius: CGFloat {
            switch self {
            case .compact: Theme.Radius.sm
            case .header: Theme.Radius.md
            case .large: Theme.Radius.lg
            }
        }
    }

    let type: String
    var size: Size = .header

    /// DDEV appends the version with no separator (`drupal10`), so stripping trailing digits
    /// recovers the shared brand logo.
    private var logo: NSImage? {
        let key = type.lowercased()
        if let logo = NSImage(named: "logo-\(key)") {
            return logo
        }
        let baseKey = String(key.reversed().drop(while: \.isNumber).reversed())
        guard baseKey != key else { return nil }
        return NSImage(named: "logo-\(baseKey)")
    }

    var body: some View {
        if let logo {
            Image(nsImage: logo)
                .resizable()
                .scaledToFit()
                .frame(height: size.logoHeight)
                .frame(maxWidth: size.maxLogoWidth)
        } else {
            Text(type.uppercased())
                .font(Theme.Typography.badge)
                .foregroundStyle(.secondary)
                .padding(.horizontal, size.fallbackPadding.h)
                .padding(.vertical, size.fallbackPadding.v)
                .background(Theme.Colors.cardBackground)
                .clipShape(.rect(cornerRadius: size.fallbackCornerRadius))
        }
    }
}
