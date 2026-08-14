import Foundation

/// Shared copy for actions that only work against a running project - kept in one place so every
/// surface (context menus, Project Detail's controls, Service Detail's "View Logs") reads the same.
enum RunningRequirement {
    /// Context-menu items don't show hover tooltips on macOS, so the reason has to live in the
    /// title text itself.
    static let menuTitleSuffix = " (Requires Running)"
    /// For ordinary controls (toolbar/footer buttons), where `.help()` tooltips do render.
    static let tooltip = "Start the project to use this"
}
