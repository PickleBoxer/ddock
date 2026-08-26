import Foundation

/// Draft state for the URLs page's "Additional Hostnames"/"Additional FQDNs" editors - the actual
/// `ddev config` knobs that produce new entries in `describeWave.urls` (which is itself derived,
/// read-only). A narrow slice of `ProjectConfigState`'s same Draft/snapshot/batched-save pattern
/// (ADR-0013), scoped to just these two fields rather than reusing that whole page's state, since
/// this page has no use for project type/PHP/database/etc.
@Observable
@MainActor
final class URLsEditorState {
    var additionalHostnames: [String] = []
    var additionalFQDNs: [String] = []
    var isLoading = true
    /// Set after a successful save, mirroring `ProjectConfigState.showRestartBanner` - DDEV only
    /// picks up a new hostname/FQDN in its router on next start/restart.
    var showRestartBanner = false

    let approot: String
    private let id: DDEVProjectRecord.ID
    private let ddev: any ProjectConfigExecuting
    private let operationLock: ProjectOperationLock
    private let detailStore: any ProjectDetailCaching

    private struct Snapshot: Equatable {
        var additionalHostnames: [String] = []
        var additionalFQDNs: [String] = []
    }

    private var snapshot = Snapshot()

    init(
        id: DDEVProjectRecord.ID, approot: String, ddev: any ProjectConfigExecuting,
        operationLock: ProjectOperationLock, detailStore: any ProjectDetailCaching
    ) {
        self.id = id
        self.approot = approot
        self.ddev = ddev
        self.operationLock = operationLock
        self.detailStore = detailStore
    }

    var isDirty: Bool {
        additionalHostnames != snapshot.additionalHostnames || additionalFQDNs != snapshot.additionalFQDNs
    }

    var isValid: Bool {
        additionalHostnames.allSatisfy(DDEVConfigValidation.isValidHostname)
            && additionalFQDNs.allSatisfy(DDEVConfigValidation.isValidFQDN)
    }

    var isRunning: Bool { detailStore.detail(for: id)?.isRunning ?? false }

    func load() async {
        let fields = await ddev.fetchProjectConfigFileFields(approot: approot)
        additionalHostnames = fields.additionalHostnames
        additionalFQDNs = fields.additionalFQDNs
        snapshot = Snapshot(additionalHostnames: additionalHostnames, additionalFQDNs: additionalFQDNs)
        isLoading = false
    }

    func discardDraft() {
        additionalHostnames = snapshot.additionalHostnames
        additionalFQDNs = snapshot.additionalFQDNs
    }

    /// Sends only the fields that actually changed, as one batched `ddev config` invocation
    /// (ADR-0013) - never one call per field. Reloads from source afterward regardless of success
    /// or failure, and refreshes the describe wave so the "Current URLs" list picks up anything
    /// the router already serves without a restart.
    func save() async {
        guard isValid, isDirty else { return }
        var flags: [String: ProjectConfigFlagValue] = [:]
        if additionalHostnames != snapshot.additionalHostnames {
            flags["additional-hostnames"] = .list(additionalHostnames)
        }
        if additionalFQDNs != snapshot.additionalFQDNs {
            flags["additional-fqdns"] = .list(additionalFQDNs)
        }
        await operationLock.run(.setProjectConfig, for: id) {
            () async throws(DDEVError) in try await self.ddev.setProjectConfig(flags, approot: self.approot)
        }
        let succeeded = operationLock.error(for: id) == nil
        await detailStore.fetchDetail(for: id)
        await load()
        showRestartBanner = succeeded && isRunning
    }
}
