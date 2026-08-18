import SwiftUI

struct SettingsSearchEntry: Identifiable {
    let id: String
    let label: String
    let category: SettingsCategory
}

/// Hand-authored: one entry per addressable control, kept in sync by hand - there's no reflection
/// shortcut for enumerating a `Form`'s rows and labels at runtime
/// (`.scratch/settings-redesign-v2/research/search-jump-to-control.md`). Every `id` here has a
/// matching `.id(_:)` anchor at its control's call site in the matching `*SettingsSection`.
let settingsSearchIndex: [SettingsSearchEntry] = [
    .init(id: "general.ddevStatus", label: "DDEV Status", category: .general),
    .init(id: "general.checkEnvironment", label: "Check Environment", category: .general),
    .init(id: "general.launchAtLogin", label: "Launch DDock at Login", category: .general),
    .init(id: "general.projectListCollapseThreshold", label: "Projects Shown Before Collapsing", category: .general),
    .init(id: "apps.defaultEditor", label: "Default Editor", category: .apps),
    .init(id: "apps.preferredTerminal", label: "Preferred Terminal", category: .apps),
    .init(id: "projects.addFolder", label: "Project Folders", category: .projects),
    .init(id: "global.performanceMode", label: "Performance Mode", category: .global),
    .init(id: "global.routerHTTPPort", label: "Router HTTP Port", category: .global),
    .init(id: "global.routerHTTPSPort", label: "Router HTTPS Port", category: .global),
    .init(id: "global.bindAllInterfaces", label: "Router Bind All Interfaces", category: .global),
    .init(id: "global.mailpitHTTPPort", label: "Mailpit HTTP Port", category: .global),
    .init(id: "global.mailpitHTTPSPort", label: "Mailpit HTTPS Port", category: .global),
    .init(id: "global.instrumentation", label: "Instrumentation Opt-In", category: .global),
    .init(id: "global.projectTLD", label: "Project TLD", category: .global),
    .init(id: "global.hardenedImages", label: "Use Hardened Images", category: .global),
    .init(id: "sharing.shareDefaultProvider", label: "Default Share Provider", category: .sharing),
    .init(id: "sharing.ngrokInstall", label: "ngrok Installed", category: .sharing),
    .init(id: "sharing.ngrokAuthtoken", label: "ngrok Authtoken", category: .sharing),
    .init(id: "sharing.cloudflaredInstall", label: "Cloudflared Installed", category: .sharing),
    .init(id: "sharing.cloudflaredLogin", label: "Cloudflared Login", category: .sharing),
    .init(id: "maintenance.poweroff", label: "Poweroff", category: .maintenance),
    .init(id: "maintenance.cleanAll", label: "Clean All", category: .maintenance),
    .init(id: "maintenance.deleteImages", label: "Delete All Images", category: .maintenance),
]

/// Shared by every `*SettingsSection` to flash whichever row a search jump landed on.
func searchHighlightBackground(_ id: String, highlightedID: String?) -> Color? {
    highlightedID == id ? Color.yellow.opacity(0.3) : nil
}
