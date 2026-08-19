import SwiftUI

struct SettingsSearchEntry: Identifiable {
    let id: String
    let label: String
    let category: SettingsCategory
}

/// Each `*SettingsSection` owns its own `searchEntries`, declared next to the `.id(_:)` anchors
/// they describe - this just concatenates them. There's no reflection shortcut for enumerating a
/// `Form`'s rows and labels at runtime (`.scratch/settings-redesign-v2/research/search-jump-to-control.md`).
let settingsSearchIndex: [SettingsSearchEntry] =
    GeneralSettingsSection.searchEntries
    + AppsSettingsSection.searchEntries
    + ProjectsSettingsSection.searchEntries
    + GlobalSettingsSection.searchEntries
    + ShareSettingsSection.searchEntries
    + MaintenanceSettingsSection.searchEntries

/// Shared by every `*SettingsSection` to flash whichever row a search jump landed on.
func searchHighlightBackground(_ id: String, highlightedID: String?) -> Color? {
    highlightedID == id ? Color.yellow.opacity(0.3) : nil
}
