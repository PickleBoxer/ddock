import Foundation

/// Draft state for the Project Config page (ticket 07, ADR-0013) - both reads are forced fresh
/// every time `load()` runs, never a launch-scoped snapshot, matching the "edit surfaces read
/// fresh" principle applied everywhere else in this effort:
/// - Describe-sourced fields come from `detailStore.fetchDetail(for:)` - ticket 02/03's own
///   describe-wave machinery, reused rather than a separate ad hoc `describe` call. `Loadable`
///   always re-runs its command on `fetch`, so this is already a forced-fresh call, and its
///   result lands in `ProjectStore` too, which is exactly what a successful write should refresh.
/// - File-sourced fields come from `ddev.fetchProjectConfigFileFields(approot:)`, the one narrow
///   file-read exception (ADR-0010).
///
/// Edits accumulate here as a Draft (see `CONTEXT.md`) rather than committing per field - `save()`
/// sends only the fields that differ from `snapshot` as one batched `ddev config` invocation
/// (`ProjectOperationLock.run`, ADR-0011), then reloads every field from source regardless of
/// success or failure, discarding the Draft either way.
@Observable
@MainActor
final class ProjectConfigState {
    // MARK: - Describe-sourced (`detailStore.detail(for:)`)

    var projectType = ""
    var docroot = ""
    var phpVersion = ""
    var webserverType = ""
    /// `type:version` combined, matching `--database`'s own single-flag shape (e.g. "postgres:18")
    /// - `ddev` has no separate flag to set only the type or only the version.
    var database = ""
    var xdebugEnabled = false
    /// `describe -j` reports this as the *effective* (merged-with-global) value, not necessarily a
    /// raw per-project override - editing and saving an inherited value pins it as an explicit
    /// override from then on, the same tradeoff `GlobalSettingsSection`'s picker already accepts
    /// for the equivalent global-level control.
    var performanceMode = ""
    var xhprofMode = ""
    var failOnHookFail = false
    var nodejsVersion = ""

    // MARK: - File-sourced (`ddev.fetchProjectConfigFileFields(approot:)`)

    /// Comma-separated for display/edit - split back into `[String]` only at write time.
    var additionalHostnames = ""
    var additionalFQDNs = ""
    var useDNSWhenPossible = true
    var composerVersion = ""
    var composerRoot = ""
    var corepackEnable = false
    var webEnvironment = ""
    var uploadDirs = ""
    var shareDefaultProvider = ""

    var isLoading = true
    /// Set after any successful Save, regardless of which fields changed (ADR-0013: DDEV's own
    /// docs don't confirm a precise per-field restart requirement, so this is deliberately
    /// unconditional rather than false precision). The view gates showing it on whether this
    /// project is actually running right now.
    var showRestartBanner = false

    private let id: DDEVProjectRecord.ID
    private let approot: String
    private let ddev: any ProjectConfigExecuting
    private let operationLock: ProjectOperationLock
    private let detailStore: any ProjectDetailCaching

    /// The last-loaded-or-saved values, compared against the live properties above to compute
    /// `isDirty` and, at save time, exactly which fields changed.
    private struct Snapshot: Equatable {
        var projectType = ""
        var docroot = ""
        var phpVersion = ""
        var webserverType = ""
        var database = ""
        var xdebugEnabled = false
        var performanceMode = ""
        var xhprofMode = ""
        var failOnHookFail = false
        var nodejsVersion = ""
        var additionalHostnames = ""
        var additionalFQDNs = ""
        var useDNSWhenPossible = true
        var composerVersion = ""
        var composerRoot = ""
        var corepackEnable = false
        var webEnvironment = ""
        var uploadDirs = ""
        var shareDefaultProvider = ""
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

    /// One entry per settable field, kept here rather than as loose strings so no call site can
    /// typo a flag name - mirrors `GlobalConfigState.Field`.
    enum Field: CaseIterable {
        case projectType, docroot, phpVersion, webserverType, database, xdebugEnabled
        case performanceMode, xhprofMode, failOnHookFail, nodejsVersion
        case additionalHostnames, additionalFQDNs, useDNSWhenPossible, composerVersion
        case composerRoot, corepackEnable, webEnvironment, uploadDirs, shareDefaultProvider

        var flagName: String {
            switch self {
            case .projectType: "project-type"
            case .docroot: "docroot"
            case .phpVersion: "php-version"
            case .webserverType: "webserver-type"
            case .database: "database"
            case .xdebugEnabled: "xdebug-enabled"
            case .performanceMode: "performance-mode"
            case .xhprofMode: "xhprof-mode"
            case .failOnHookFail: "fail-on-hook-fail"
            case .nodejsVersion: "nodejs-version"
            case .additionalHostnames: "additional-hostnames"
            case .additionalFQDNs: "additional-fqdns"
            case .useDNSWhenPossible: "use-dns-when-possible"
            case .composerVersion: "composer-version"
            case .composerRoot: "composer-root"
            case .corepackEnable: "corepack-enable"
            case .webEnvironment: "web-environment"
            case .uploadDirs: "upload-dirs"
            case .shareDefaultProvider: "share-default-provider"
            }
        }
    }

    var isDirty: Bool { currentSnapshot != snapshot }

    var isRunning: Bool { detailStore.detail(for: id)?.isRunning ?? false }

    func load() async {
        await detailStore.fetchDetail(for: id)
        applyDescribeFields()
        applyFileFields(await ddev.fetchProjectConfigFileFields(approot: approot))
        snapshot = currentSnapshot
        isLoading = false
    }

    private func applyDescribeFields() {
        guard let record = detailStore.detail(for: id) else { return }
        projectType = record.type
        docroot = record.docroot
        nodejsVersion = record.nodejsVersion ?? ""
        guard let describeWave = record.describeWave else { return }
        phpVersion = describeWave.phpVersion ?? ""
        webserverType = describeWave.webserverType ?? ""
        database = [describeWave.databaseType, describeWave.databaseVersion].compactMap { $0 }.joined(separator: ":")
        xdebugEnabled = describeWave.xdebugEnabled
        performanceMode = describeWave.performanceMode ?? ""
        xhprofMode = describeWave.xhprofMode ?? ""
        failOnHookFail = describeWave.failOnHookFail
    }

    private func applyFileFields(_ fields: DDEVProjectConfigFileFields) {
        additionalHostnames = fields.additionalHostnames.joined(separator: ", ")
        additionalFQDNs = fields.additionalFQDNs.joined(separator: ", ")
        useDNSWhenPossible = fields.useDNSWhenPossible
        composerVersion = fields.composerVersion
        composerRoot = fields.composerRoot
        corepackEnable = fields.corepackEnable
        webEnvironment = fields.webEnvironment.joined(separator: ", ")
        uploadDirs = fields.uploadDirs.joined(separator: ", ")
        shareDefaultProvider = fields.shareDefaultProvider
    }

    /// Resets every live property back to `snapshot`, discarding the Draft without writing
    /// anything - synchronous, since there's nothing to re-fetch that isn't already in memory.
    func discardDraft() {
        projectType = snapshot.projectType
        docroot = snapshot.docroot
        phpVersion = snapshot.phpVersion
        webserverType = snapshot.webserverType
        database = snapshot.database
        xdebugEnabled = snapshot.xdebugEnabled
        performanceMode = snapshot.performanceMode
        xhprofMode = snapshot.xhprofMode
        failOnHookFail = snapshot.failOnHookFail
        nodejsVersion = snapshot.nodejsVersion
        additionalHostnames = snapshot.additionalHostnames
        additionalFQDNs = snapshot.additionalFQDNs
        useDNSWhenPossible = snapshot.useDNSWhenPossible
        composerVersion = snapshot.composerVersion
        composerRoot = snapshot.composerRoot
        corepackEnable = snapshot.corepackEnable
        webEnvironment = snapshot.webEnvironment
        uploadDirs = snapshot.uploadDirs
        shareDefaultProvider = snapshot.shareDefaultProvider
    }

    /// Sends only the fields that differ from `snapshot`, as flags on one batched `ddev config`
    /// invocation (ADR-0013) - never one call per field. Reloads every field from source
    /// afterward regardless of success or failure; the failure itself surfaces via
    /// `operationLock.error(for:)`, same as every other project mutation in this window.
    func save() async {
        let dirtyFields = Field.allCases.filter(differsFromSnapshot)
        guard !dirtyFields.isEmpty else { return }
        let flags = Dictionary(uniqueKeysWithValues: dirtyFields.map { ($0.flagName, flagValue(for: $0)) })
        await operationLock.run(.setProjectConfig, for: id) {
            () async throws(DDEVError) in try await self.ddev.setProjectConfig(flags, approot: self.approot)
        }
        let succeeded = operationLock.error(for: id) == nil
        await reloadFromSource()
        showRestartBanner = succeeded
    }

    private func reloadFromSource() async {
        await detailStore.fetchDetail(for: id)
        applyDescribeFields()
        applyFileFields(await ddev.fetchProjectConfigFileFields(approot: approot))
        snapshot = currentSnapshot
    }

    private var currentSnapshot: Snapshot {
        Snapshot(
            projectType: projectType, docroot: docroot, phpVersion: phpVersion, webserverType: webserverType,
            database: database, xdebugEnabled: xdebugEnabled, performanceMode: performanceMode, xhprofMode: xhprofMode,
            failOnHookFail: failOnHookFail, nodejsVersion: nodejsVersion, additionalHostnames: additionalHostnames,
            additionalFQDNs: additionalFQDNs, useDNSWhenPossible: useDNSWhenPossible, composerVersion: composerVersion,
            composerRoot: composerRoot, corepackEnable: corepackEnable, webEnvironment: webEnvironment,
            uploadDirs: uploadDirs, shareDefaultProvider: shareDefaultProvider
        )
    }

    private func differsFromSnapshot(_ field: Field) -> Bool {
        switch field {
        case .projectType: projectType != snapshot.projectType
        case .docroot: docroot != snapshot.docroot
        case .phpVersion: phpVersion != snapshot.phpVersion
        case .webserverType: webserverType != snapshot.webserverType
        case .database: database != snapshot.database
        case .xdebugEnabled: xdebugEnabled != snapshot.xdebugEnabled
        case .performanceMode: performanceMode != snapshot.performanceMode
        case .xhprofMode: xhprofMode != snapshot.xhprofMode
        case .failOnHookFail: failOnHookFail != snapshot.failOnHookFail
        case .nodejsVersion: nodejsVersion != snapshot.nodejsVersion
        case .additionalHostnames: additionalHostnames != snapshot.additionalHostnames
        case .additionalFQDNs: additionalFQDNs != snapshot.additionalFQDNs
        case .useDNSWhenPossible: useDNSWhenPossible != snapshot.useDNSWhenPossible
        case .composerVersion: composerVersion != snapshot.composerVersion
        case .composerRoot: composerRoot != snapshot.composerRoot
        case .corepackEnable: corepackEnable != snapshot.corepackEnable
        case .webEnvironment: webEnvironment != snapshot.webEnvironment
        case .uploadDirs: uploadDirs != snapshot.uploadDirs
        case .shareDefaultProvider: shareDefaultProvider != snapshot.shareDefaultProvider
        }
    }

    private func flagValue(for field: Field) -> ProjectConfigFlagValue {
        switch field {
        case .projectType: .scalar(projectType)
        case .docroot: .scalar(docroot)
        case .phpVersion: .scalar(phpVersion)
        case .webserverType: .scalar(webserverType)
        case .database: .scalar(database)
        case .xdebugEnabled: .scalar(xdebugEnabled ? "true" : "false")
        case .performanceMode: .scalar(performanceMode)
        case .xhprofMode: .scalar(xhprofMode)
        case .failOnHookFail: .scalar(failOnHookFail ? "true" : "false")
        case .nodejsVersion: .scalar(nodejsVersion)
        case .additionalHostnames: .list(Self.splitList(additionalHostnames))
        case .additionalFQDNs: .list(Self.splitList(additionalFQDNs))
        case .useDNSWhenPossible: .scalar(useDNSWhenPossible ? "true" : "false")
        case .composerVersion: .scalar(composerVersion)
        case .composerRoot: .scalar(composerRoot)
        case .corepackEnable: .scalar(corepackEnable ? "true" : "false")
        case .webEnvironment: .list(Self.splitList(webEnvironment))
        case .uploadDirs: .list(Self.splitList(uploadDirs))
        case .shareDefaultProvider: .scalar(shareDefaultProvider)
        }
    }

    private static func splitList(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
