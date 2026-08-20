import Foundation

/// Live state for the Project Config page (ticket 07) - both reads are forced fresh every time
/// `load()` runs, never a launch-scoped snapshot, matching the "edit surfaces read fresh"
/// principle applied everywhere else in this effort:
/// - Describe-sourced fields come from `detailStore.fetchDetail(for:)` - ticket 02/03's own
///   describe-wave machinery, reused rather than a separate ad hoc `describe` call. `Loadable`
///   always re-runs its command on `fetch`, so this is already a forced-fresh call, and its
///   result lands in `ProjectStore` too, which is exactly what a successful write should refresh
///   (scope item 4) - one call serves both purposes.
/// - File-sourced fields come from `ddev.fetchProjectConfigFileFields(approot:)`, the one narrow
///   file-read exception (ADR-0010).
///
/// Every field's write goes through its own `ddev config --flag=value` call
/// (`ProjectOperationLock.run`, ADR-0011) - a failure on one field never touches another's
/// in-progress edit, matching `GlobalConfigState`'s existing revert-only-the-failed-field shape.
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

    private let id: DDEVProjectRecord.ID
    private let approot: String
    private let ddev: any ProjectConfigExecuting
    private let operationLock: ProjectOperationLock
    private let detailStore: any ProjectDetailCaching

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

        /// Whether a successful write to this field should refresh from the file read or from
        /// `detailStore`'s describe wave (scope item 4).
        var isFileSourced: Bool {
            switch self {
            case .additionalHostnames, .additionalFQDNs, .useDNSWhenPossible, .composerVersion,
                 .composerRoot, .corepackEnable, .webEnvironment, .uploadDirs, .shareDefaultProvider:
                true
            default:
                false
            }
        }
    }

    func load() async {
        await detailStore.fetchDetail(for: id)
        applyDescribeFields()
        applyFileFields(await ddev.fetchProjectConfigFileFields(approot: approot))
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

    func commit(_ field: Field) async {
        switch field {
        case .projectType: await commitScalar(field, value: projectType)
        case .docroot: await commitScalar(field, value: docroot)
        case .phpVersion: await commitScalar(field, value: phpVersion)
        case .webserverType: await commitScalar(field, value: webserverType)
        case .database: await commitScalar(field, value: database)
        case .xdebugEnabled: await commitScalar(field, value: xdebugEnabled ? "true" : "false")
        case .performanceMode: await commitScalar(field, value: performanceMode)
        case .xhprofMode: await commitScalar(field, value: xhprofMode)
        case .failOnHookFail: await commitScalar(field, value: failOnHookFail ? "true" : "false")
        case .nodejsVersion: await commitScalar(field, value: nodejsVersion)
        case .additionalHostnames: await commitList(field, text: additionalHostnames)
        case .additionalFQDNs: await commitList(field, text: additionalFQDNs)
        case .useDNSWhenPossible: await commitScalar(field, value: useDNSWhenPossible ? "true" : "false")
        case .composerVersion: await commitScalar(field, value: composerVersion)
        case .composerRoot: await commitScalar(field, value: composerRoot)
        case .corepackEnable: await commitScalar(field, value: corepackEnable ? "true" : "false")
        case .webEnvironment: await commitList(field, text: webEnvironment)
        case .uploadDirs: await commitList(field, text: uploadDirs)
        case .shareDefaultProvider: await commitScalar(field, value: shareDefaultProvider)
        }
    }

    private func commitScalar(_ field: Field, value: String) async {
        await runAndRefresh(field) {
            () async throws(DDEVError) in try await self.ddev.setProjectConfig(flag: field.flagName, value: value, approot: self.approot)
        }
    }

    private func commitList(_ field: Field, text: String) async {
        let values = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        await runAndRefresh(field) {
            () async throws(DDEVError) in try await self.ddev.setProjectConfig(flag: field.flagName, values: values, approot: self.approot)
        }
    }

    /// Refreshes from source after every attempt, success or failure alike - on failure this
    /// discards the optimistic edit (re-reading it back from `ddev`, same effect as
    /// `GlobalConfigState`'s "revert only the failed field"); on success it normalizes display to
    /// whatever `ddev` actually persisted. The failure itself surfaces via `operationLock.error(for:)`
    /// - the view wires `.operationErrorAlert(_:for:)` onto it, same as every other project
    /// mutation in this window (`ProjectDetailView`/`DatabaseDetailView`), rather than a second,
    /// separate error surface.
    private func runAndRefresh(_ field: Field, action: () async throws(DDEVError) -> Void) async {
        await operationLock.run(.setProjectConfig(flag: field.flagName), for: id, action: action)
        if field.isFileSourced {
            applyFileFields(await ddev.fetchProjectConfigFileFields(approot: approot))
        } else {
            await detailStore.fetchDetail(for: id)
            applyDescribeFields()
        }
    }
}
