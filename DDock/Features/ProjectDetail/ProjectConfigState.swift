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
///
/// Every constrained field's valid-value list (`*Options`/`*Hints` below) is read fresh from the
/// installed `ddev` binary on each `load()`/reload - a fast local process call with no caching
/// needed (ADR-0014). `docroot`/`composerRoot`/`uploadDirs` are populated exclusively through a
/// folder picker scoped to the project root (ADR-0014's "Project-root boundary"); nothing here
/// accepts a manually typed path.
@Observable
@MainActor
final class ProjectConfigState {
    // MARK: - Describe-sourced (`detailStore.detail(for:)`)

    var projectType = ""
    /// Relative to `approot`, `""` for the project root itself - only ever set via a folder picker.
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

    var additionalHostnames: [String] = []
    var additionalFQDNs: [String] = []
    var useDNSWhenPossible = true
    var composerVersion = ""
    /// Relative to `approot`, `""` for the project root itself - only ever set via a folder picker.
    var composerRoot = ""
    var corepackEnable = false
    var webEnvironment: [String] = []
    /// Relative to `approot` - only ever populated via a folder picker, one row per entry.
    var uploadDirs: [String] = []
    var shareDefaultProvider = ""

    // MARK: - Completion-sourced value options (ADR-0014)

    var projectTypeOptions: [String] = []
    var phpVersionOptions: [String] = []
    var databaseOptions: [String] = []
    /// Curated hints, not a closed set - `nodejsVersion`/`composerVersion` still accept free text
    /// (ADR-0014, `DDEVConfigField.isClosedEnum`).
    var nodejsVersionHints: [String] = []
    var composerVersionHints: [String] = []

    var isLoading = true
    /// Set after any successful Save, regardless of which fields changed (ADR-0013: DDEV's own
    /// docs don't confirm a precise per-field restart requirement, so this is deliberately
    /// unconditional rather than false precision). The view gates showing it on whether this
    /// project is actually running right now.
    var showRestartBanner = false

    let approot: String
    private let id: DDEVProjectRecord.ID
    private let ddev: any ProjectConfigExecuting & DDEVConfigValueSourcing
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
        var additionalHostnames: [String] = []
        var additionalFQDNs: [String] = []
        var useDNSWhenPossible = true
        var composerVersion = ""
        var composerRoot = ""
        var corepackEnable = false
        var webEnvironment: [String] = []
        var uploadDirs: [String] = []
        var shareDefaultProvider = ""
    }

    private var snapshot = Snapshot()

    init(
        id: DDEVProjectRecord.ID, approot: String, ddev: any ProjectConfigExecuting & DDEVConfigValueSourcing,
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

    /// Gates Save alongside `isDirty` (ADR-0014, Q16): an invalid hostname/FQDN/environment row
    /// blocks Save outright rather than allowing a save with just a warning. Path-valued fields
    /// aren't included - they're only ever set via a project-root-scoped folder picker, so they
    /// can't hold an out-of-bounds value in the first place.
    var isValid: Bool {
        additionalHostnames.allSatisfy(DDEVConfigValidation.isValidHostname)
            && additionalFQDNs.allSatisfy(DDEVConfigValidation.isValidFQDN)
            && webEnvironment.allSatisfy(DDEVConfigValidation.isValidEnvironmentEntry)
    }

    var isRunning: Bool { detailStore.detail(for: id)?.isRunning ?? false }

    // MARK: - Database engine/version (ADR-0014)

    /// `database` is stored combined (`"type:version"`, matching `--database`'s own single-flag
    /// shape), but the UI presents it as two dependent Pickers - this is the model-side half of
    /// that split, kept here rather than in the view so it's plain, testable logic.
    var currentDatabaseEngine: String {
        String(database.split(separator: ":", maxSplits: 1).first ?? "")
    }

    var currentDatabaseVersion: String {
        let parts = database.split(separator: ":", maxSplits: 1)
        return parts.count > 1 ? String(parts[1]) : ""
    }

    /// Unique engines, in the order `ddev __complete`'s own combos list them.
    var databaseEngines: [String] {
        var seen: [String] = []
        for combo in databaseOptions {
            let engine = String(combo.split(separator: ":", maxSplits: 1).first ?? "")
            if !seen.contains(engine) { seen.append(engine) }
        }
        return seen
    }

    func databaseVersions(for engine: String) -> [String] {
        databaseOptions.compactMap { combo in
            let parts = combo.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, parts[0] == engine else { return nil }
            return String(parts[1])
        }
    }

    /// Resets the version to the first one valid for the new engine, unless the current version
    /// happens to already be valid there too.
    func setDatabaseEngine(_ newEngine: String) {
        let versions = databaseVersions(for: newEngine)
        let version = versions.contains(currentDatabaseVersion) ? currentDatabaseVersion : (versions.first ?? "")
        database = "\(newEngine):\(version)"
    }

    func setDatabaseVersion(_ newVersion: String) {
        database = "\(currentDatabaseEngine):\(newVersion)"
    }

    func load() async {
        await loadFromSource()
        isLoading = false
    }

    /// `describe`/file-fields are mutually independent (each only feeds its own `apply*` call) and
    /// run in their own `Task`s, not `async let` - `async let`'s child task requires its captures
    /// to be `Sendable`, which the `any ProjectConfigExecuting`/`any ProjectDetailCaching`
    /// existentials aren't; a plain `Task { }` created from this `@MainActor` method inherits that
    /// isolation instead, so the capture needs no `Sendable` at all, while the actual slow work
    /// (`Shell.run`, marked `@concurrent`) still hops off-actor and runs concurrently regardless of
    /// what encloses it.
    ///
    /// Completion-sourced option lists aren't fetched here at all - see `load*OptionsIfNeeded()`
    /// below. The page should open showing every currently configured value as fast as possible;
    /// the five `ddev __complete` process spawns behind the Pickers' full choice lists are only
    /// paid for once the user actually opens the sidebar category that needs them.
    private func loadFromSource() async {
        let describeTask = Task { await detailStore.fetchDetail(for: id) }
        let fileFieldsTask = Task { await ddev.fetchProjectConfigFileFields(approot: approot) }
        await describeTask.value
        applyDescribeFields()
        applyFileFields(await fileFieldsTask.value)
        snapshot = currentSnapshot
    }

    private var didLoadProjectTypeOptions = false
    private var didLoadRuntimeOptions = false
    private var didLoadComposerHints = false

    /// Called when the "General" sidebar category is opened - not before.
    func loadProjectTypeOptionsIfNeeded() {
        guard !didLoadProjectTypeOptions else { return }
        didLoadProjectTypeOptions = true
        Task { projectTypeOptions = await ddev.validConfigValues(for: .projectType) }
    }

    /// Called when the "Runtime" sidebar category is opened - not before.
    func loadRuntimeOptionsIfNeeded() {
        guard !didLoadRuntimeOptions else { return }
        didLoadRuntimeOptions = true
        Task { phpVersionOptions = await ddev.validConfigValues(for: .phpVersion) }
        Task { databaseOptions = await ddev.validConfigValues(for: .database) }
        Task { nodejsVersionHints = Self.mergedNodejsHints(await ddev.validConfigValues(for: .nodejsVersion)) }
    }

    /// Called when the "Composer & Corepack" sidebar category is opened - not before.
    func loadComposerHintsIfNeeded() {
        guard !didLoadComposerHints else { return }
        didLoadComposerHints = true
        Task { composerVersionHints = await ddev.validConfigValues(for: .composerVersion) }
    }

    /// `ddev __complete config --nodejs-version=` only hints at the current default plus the
    /// `auto`/`engine` keywords (confirmed live: v1.25.2 returns just `24`, `auto`, `engine`), not a
    /// real version list - too sparse to be a useful suggestion menu on its own (ADR-0014 addendum).
    /// Recent LTS majors are merged in ahead of it; `nodejsVersion` still accepts any typed value
    /// regardless, since this field isn't a closed enum.
    private static func mergedNodejsHints(_ dynamicHints: [String]) -> [String] {
        let recentLTSMajors = ["18", "20", "22", "24"]
        var seen = Set<String>()
        return (recentLTSMajors + dynamicHints).filter { seen.insert($0).inserted }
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
        additionalHostnames = fields.additionalHostnames
        additionalFQDNs = fields.additionalFQDNs
        useDNSWhenPossible = fields.useDNSWhenPossible
        composerVersion = fields.composerVersion
        composerRoot = fields.composerRoot
        corepackEnable = fields.corepackEnable
        webEnvironment = fields.webEnvironment
        uploadDirs = fields.uploadDirs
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
        guard isValid else { return }
        let dirtyFields = Field.allCases.filter(differsFromSnapshot)
        guard !dirtyFields.isEmpty else { return }
        let flags = Dictionary(uniqueKeysWithValues: dirtyFields.map { ($0.flagName, flagValue(for: $0)) })
        await operationLock.run(.setProjectConfig, for: id) {
            () async throws(DDEVError) in try await self.ddev.setProjectConfig(flags, approot: self.approot)
        }
        let succeeded = operationLock.error(for: id) == nil
        await loadFromSource()
        showRestartBanner = succeeded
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
        case .additionalHostnames: .list(additionalHostnames)
        case .additionalFQDNs: .list(additionalFQDNs)
        case .useDNSWhenPossible: .scalar(useDNSWhenPossible ? "true" : "false")
        case .composerVersion: .scalar(composerVersion)
        case .composerRoot: .scalar(composerRoot)
        case .corepackEnable: .scalar(corepackEnable ? "true" : "false")
        case .webEnvironment: .list(webEnvironment)
        case .uploadDirs: .list(uploadDirs)
        case .shareDefaultProvider: .scalar(shareDefaultProvider)
        }
    }
}
