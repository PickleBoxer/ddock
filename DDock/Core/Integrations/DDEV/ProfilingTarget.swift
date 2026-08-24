import Foundation

/// DDEV has two independent profiling features sharing one on/off switch's worth of UI: XHGui
/// (`ddev xhgui`) and XHProf's classic `prepend`-mode web UI (`ddev xhprof`) - genuinely separate
/// commands, not two names for the same feature. Which one is live for a project is its *effective*
/// `xhprof_mode`, which `ddev describe` already reports merged (a project override, falling back to
/// the global default) in `describeWave.xhprofMode` - no separate global-config read is needed.
/// Shared by `ProjectDetailRows.ProfilingToggleRow` and `ProjectActionMenu`'s Debug submenu so both
/// surfaces dispatch identically.
enum ProfilingTarget: Equatable {
    case xhgui
    case prepend

    /// `nil` when the mode is unknown (describe wave not loaded yet) or set to anything else -
    /// callers should show a loading/neutral state rather than guess which command to drive.
    init?(xhprofMode: String?) {
        switch xhprofMode {
        case "xhgui": self = .xhgui
        case "prepend": self = .prepend
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .xhgui: "XHGui Profiling"
        case .prepend: "XHProf Profiling"
        }
    }

    var description: String {
        switch self {
        case .xhgui: "Records request performance for review in XHGui's web UI."
        case .prepend: "Records request performance for review in XHProf's web UI."
        }
    }

    func isEnabled(for id: DDEVProjectRecord.ID, store: any ProjectMaintaining) -> Bool {
        switch self {
        case .xhgui: store.xhguiEnabled(for: id)
        case .prepend: store.xhprofEnabled(for: id)
        }
    }

    func isLoadingStatus(for id: DDEVProjectRecord.ID, store: any ProjectMaintaining) -> Bool {
        switch self {
        case .xhgui: store.isLoadingXHGuiStatus(for: id)
        case .prepend: store.isLoadingXhprofStatus(for: id)
        }
    }

    func isToggling(for id: DDEVProjectRecord.ID, store: any ProjectMaintaining) -> Bool {
        switch self {
        case .xhgui: store.isTogglingXHGui(currentlyEnabled: store.xhguiEnabled(for: id), for: id)
        case .prepend: store.isTogglingXhprof(currentlyEnabled: store.xhprofEnabled(for: id), for: id)
        }
    }

    /// `prepend` mode's analysis UI is a path on the project's own URL - DDEV's docs describe it
    /// literally as `https://<projectname>.ddev.site/xhprof`, so no dedicated URL field is needed.
    func openURL(for project: DDEVProjectRecord) -> String? {
        switch self {
        case .xhgui: project.xhguiHTTPSURL ?? project.xhguiURL
        case .prepend: project.primaryURL.map { $0 + "/xhprof" }
        }
    }

    func setEnabled(_ enabled: Bool, for id: DDEVProjectRecord.ID, approot: String, store: any ProjectMaintaining) async {
        switch self {
        case .xhgui: await store.setXHGui(enabled: enabled, for: id, approot: approot)
        case .prepend: await store.setXhprof(enabled: enabled, for: id, approot: approot)
        }
    }
}
