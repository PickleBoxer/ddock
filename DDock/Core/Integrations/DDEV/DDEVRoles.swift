import Foundation

/// `DDEV`'s global-configuration slice: `ddev config global`'s read/write and the performance-mode
/// reset. Settings' Global and Sharing panes depend on this, not the whole `DDEV` class.
protocol GlobalConfigExecuting: AnyObject {
    func fetchGlobalConfig() async throws(DDEVError) -> DDEVGlobalConfig
    /// One batched `ddev config global` invocation covering every changed field in a Draft Save
    /// (ADR-0013) - `flags` keys are bare flag names, never prefixed with `--`.
    func setGlobalConfig(_ flags: [String: String]) async throws(DDEVError)
    func resetPerformanceMode() async throws(DDEVError)
}

/// `DDEV`'s system-wide maintenance slice: poweroff/clean/prune, none of it project-scoped.
/// Settings' Maintenance pane depends on this, not the whole `DDEV` class.
protocol MaintenanceExecuting: AnyObject {
    func poweroff() async throws(DDEVError)
    func cleanAll() async throws(DDEVError)
    func deleteAllImages() async throws(DDEVError)
}

/// `DDEV`'s project-fetch slice: the project list and per-project detail. `ProjectStore` depends
/// on this, not the whole class.
protocol ProjectFetchExecuting: AnyObject {
    func fetchProjects() async throws(DDEVError) -> [DDEVProjectRecord]
    func describe(_ projectName: String) async throws(DDEVError) -> DDEVProjectRecord.DescribeFields
}

/// `DDEV`'s lifecycle slice: start/stop/restart and handing off to a project's GUI client.
/// `ProjectStore` depends on this, not the whole class.
protocol ProjectLifecycleExecuting: AnyObject {
    func perform(_ command: DDEV.LifecycleCommand, for projectName: String) async throws(DDEVError)
    func launchGUIClient(_ command: String, at approot: String) async
}

/// `DDEV`'s database slice: snapshot create/restore/delete/export/import and diagnostics.
/// `ProjectStore` depends on this, not the whole class.
protocol DatabaseOperationExecuting: AnyObject {
    func listSnapshots(_ projectName: String) async throws(DDEVError) -> [DDEVSnapshot]
    func createSnapshot(_ projectName: String, name: String?) async throws(DDEVError)
    func restoreSnapshot(name: String, approot: String) async throws(DDEVError)
    func deleteSnapshot(_ projectName: String, name: String) async throws(DDEVError)
    func exportDatabase(_ projectName: String, to destination: URL, compression: DDEV.ExportCompression) async throws(DDEVError)
    func importDatabase(_ projectName: String, from source: URL) async throws(DDEVError)
    func importFiles(approot: String, from source: URL) async throws(DDEVError)
    func checkDatabaseMatch(approot: String) async throws(DDEVError) -> String
    func volumeDatabaseVersion(approot: String) async throws(DDEVError) -> String
}

/// `DDEV`'s per-project maintenance slice: Xdebug/XHGui/XHProf toggles and project deletion.
/// `ProjectStore` depends on this, not the whole class.
protocol ProjectMaintenanceExecuting: AnyObject {
    func setXdebug(enabled: Bool, approot: String) async throws(DDEVError)
    func xdebugStatus(approot: String) async throws(DDEVError) -> Bool
    func setXHGui(enabled: Bool, approot: String) async throws(DDEVError)
    func xhguiStatus(approot: String) async throws(DDEVError) -> Bool
    func setXhprof(enabled: Bool, approot: String) async throws(DDEVError)
    func xhprofStatus(approot: String) async throws(DDEVError) -> Bool
    func deleteProject(_ projectName: String) async throws(DDEVError)
}

/// One `ddev config` flag's value for a batched Project Config Draft save (ADR-0013) - `.list`
/// values are joined via the current DDEV-version strategy (ADR-0012), matching how the per-field
/// write this replaces used to join them.
enum ProjectConfigFlagValue {
    case scalar(String)
    case list([String])
}

/// `DDEV`'s Project Config page slice (ticket 07): a fresh, uncached read of a project's
/// file-sourced fields, plus the batched write every field on that page shares (including
/// `share_default_provider`, absorbed from the former `ProjectMaintenanceExecuting` picker).
/// `ProjectConfigState` depends on this, not the whole class.
protocol ProjectConfigExecuting: AnyObject {
    func fetchProjectConfigFileFields(approot: String) async -> DDEVProjectConfigFileFields
    /// One batched `ddev config` invocation covering every changed field in a Draft Save
    /// (ADR-0013) - `flags` keys are bare flag names, never prefixed with `--`.
    func setProjectConfig(_ flags: [String: ProjectConfigFlagValue], approot: String) async throws(DDEVError)
}

/// `DDEV`'s add-on slice: catalog fetch and per-project install/remove. `AddonStore` depends on
/// this, not the whole class.
protocol AddonExecuting: AnyObject {
    func fetchAddonCatalog() async throws(DDEVError) -> [DDEVAddon]
    func fetchInstalledAddons(_ projectName: String) async throws(DDEVError) -> [DDEVInstalledAddon]
    func installAddon(_ source: String, for projectName: String) async throws(DDEVError)
    func removeAddon(_ name: String, for projectName: String) async throws(DDEVError)
}

/// `DDEV`'s config-value-source slice (ADR-0014): the valid-value set for a constrained Project
/// Config field, read directly from the installed `ddev` binary rather than mirrored from docs or a
/// network source. `ProjectConfigState` depends on this, not the whole class.
protocol DDEVConfigValueSourcing: AnyObject {
    func validConfigValues(for field: DDEVConfigField) async -> [String]
}

extension DDEV: GlobalConfigExecuting, MaintenanceExecuting, ProjectFetchExecuting, ProjectLifecycleExecuting,
    DatabaseOperationExecuting, ProjectMaintenanceExecuting, AddonExecuting, ProjectConfigExecuting,
    DDEVConfigValueSourcing {}
