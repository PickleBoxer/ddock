import SwiftUI

enum SettingsCategory: String, CaseIterable, Identifiable, Hashable {
    case general, apps, projects, global, maintenance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .apps: "Apps"
        case .projects: "Projects"
        case .global: "Global"
        case .maintenance: "Maintenance"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape.fill"
        case .apps: "app.badge.fill"
        case .projects: "folder.fill"
        case .global: "globe"
        case .maintenance: "wrench.and.screwdriver.fill"
        }
    }

    /// Decorative, not semantic - matches System Settings.app's own per-category color-coding, not
    /// a status/alert signal (see the `liquid-glass` skill's icon-tint guardrail, which is about
    /// toolbar icons specifically, not sidebar category identity tiles).
    var tint: Color {
        switch self {
        case .general: .gray
        case .apps: .blue
        case .projects: .orange
        case .global: .teal
        case .maintenance: .red
        }
    }
}
