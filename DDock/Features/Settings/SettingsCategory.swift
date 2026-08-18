import SwiftUI

/// Which sidebar section a category belongs to - DDock's own preferences vs. settings that
/// actually configure the underlying `ddev` CLI, kept visually separate so it's clear Global and
/// Maintenance affect DDEV itself, not just this app.
enum SettingsCategoryGroup: String {
    case ddock = "DDock"
    case ddev = "DDEV"
}

enum SettingsCategory: String, CaseIterable, Identifiable, Hashable {
    case general, apps, projects, global, sharing, maintenance

    var id: String { rawValue }

    var group: SettingsCategoryGroup {
        switch self {
        case .general, .apps, .projects: .ddock
        case .global, .sharing, .maintenance: .ddev
        }
    }

    var title: String {
        switch self {
        case .general: "General"
        case .apps: "Editor & Terminal"
        case .projects: "Project Folders"
        case .global: "Global"
        case .sharing: "Sharing"
        case .maintenance: "Maintenance"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape.fill"
        case .apps: "app.badge.fill"
        case .projects: "folder.fill"
        case .global: "globe"
        case .sharing: "personalhotspot"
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
        case .sharing: .cyan
        case .maintenance: .red
        }
    }
}
