import Foundation

/// `DDEV`'s global-configuration slice: `ddev config global`'s read/write and the performance-mode
/// reset. Settings' Global and Sharing panes depend on this, not the whole `DDEVExecuting` surface.
protocol GlobalConfigExecuting: AnyObject {
    func fetchGlobalConfig() async throws(DDEVError) -> DDEVGlobalConfig
    func setGlobalConfig(flag: String, value: String) async throws(DDEVError)
    func resetPerformanceMode() async throws(DDEVError)
}

/// `DDEV`'s system-wide maintenance slice: poweroff/clean/prune, none of it project-scoped.
/// Settings' Maintenance pane depends on this, not the whole `DDEVExecuting` surface.
protocol MaintenanceExecuting: AnyObject {
    func poweroff() async throws(DDEVError)
    func cleanAll() async throws(DDEVError)
    func deleteAllImages() async throws(DDEVError)
}

extension DDEV: GlobalConfigExecuting, MaintenanceExecuting {}
