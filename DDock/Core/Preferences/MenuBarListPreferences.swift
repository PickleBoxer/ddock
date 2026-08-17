import Foundation

/// Persisted DDock UI preference for the menu-bar panel's project list - unlike `GlobalConfigState`,
/// this has no `ddev config global` counterpart, so it's backed by `UserDefaults` directly.
enum MenuBarListPreferences {
    private static let collapseThresholdDefaultsKey = "MenuBarListPreferences.projectListCollapseThreshold"
    static let defaultCollapseThreshold = 3

    /// `UserDefaults.integer(forKey:)` returns 0 when unset, which is outside the Stepper's 1...10
    /// range, so 0 unambiguously means "never written" rather than a real chosen value.
    static var projectListCollapseThreshold: Int {
        get {
            let stored = UserDefaults.standard.integer(forKey: collapseThresholdDefaultsKey)
            return stored == 0 ? defaultCollapseThreshold : stored
        }
        set { UserDefaults.standard.set(newValue, forKey: collapseThresholdDefaultsKey) }
    }
}
