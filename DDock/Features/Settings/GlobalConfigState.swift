import Foundation

/// Draft state for the Global and Sharing settings panes, backed by `ddev config global` rather
/// than `UserDefaults` - `load()` reads the current values, `save()` writes back only what
/// changed (ADR-0013). One shared instance, hoisted to `SettingsView` and injected into both
/// panes (see `CONTEXT.md`'s "Draft" entry) - not one instance per pane - so a Draft started in
/// either pane is visible, and gated on, from both, including when switching between them.
@Observable
@MainActor
final class GlobalConfigState {
    var performanceMode = "none"
    var routerHTTPPort = ""
    var routerHTTPSPort = ""
    var mailpitHTTPPort = ""
    var mailpitHTTPSPort = ""
    var instrumentationOptIn = false
    var projectTLD = ""
    var routerBindAllInterfaces = false
    var useHardenedImages = false
    var shareDefaultProvider = ""

    var isLoading = true
    var errorMessage: String?
    /// Set after any successful Save, regardless of which fields changed (ADR-0013: DDEV's own
    /// docs don't confirm a precise per-field restart requirement, so this is deliberately
    /// unconditional rather than false precision). The view gates showing it on whether any
    /// project is actually running right now.
    var showRestartBanner = false

    private let ddev: any GlobalConfigExecuting
    /// System-wide half of ADR-0011 - a global config write is mutually exclusive with every
    /// project lock in either direction. Exposed (not `private`) so `SettingsCategoryDetail` can
    /// pass the same lock on to `MaintenanceSettingsSection`, which shares it (ADR-0011) but isn't
    /// part of this Draft.
    let operationLock: ProjectOperationLock
    /// Refreshed once per successful Save - global router/port/TLD settings feed every project's
    /// computed List-wave URLs, and `ddev`'s own `list -j` is what recomputes them.
    private let projectListing: any ProjectListing

    /// The last-loaded-or-saved values, compared against the live properties above to compute
    /// `isDirty` and, at save time, exactly which fields changed.
    private struct Snapshot: Equatable {
        var performanceMode = "none"
        var routerHTTPPort = ""
        var routerHTTPSPort = ""
        var mailpitHTTPPort = ""
        var mailpitHTTPSPort = ""
        var instrumentationOptIn = false
        var projectTLD = ""
        var routerBindAllInterfaces = false
        var useHardenedImages = false
        var shareDefaultProvider = ""
    }

    private var snapshot = Snapshot()

    init(ddev: any GlobalConfigExecuting, operationLock: ProjectOperationLock, projectListing: any ProjectListing) {
        self.ddev = ddev
        self.operationLock = operationLock
        self.projectListing = projectListing
    }

    /// One entry per settable field - kept here rather than as loose strings so no call site can
    /// typo a flag name. Mirrors `ProjectConfigState.Field`.
    enum Field: CaseIterable {
        case performanceMode, routerHTTPPort, routerHTTPSPort, mailpitHTTPPort, mailpitHTTPSPort
        case instrumentationOptIn, projectTLD, routerBindAllInterfaces, useHardenedImages, shareDefaultProvider

        var flagName: String {
            switch self {
            case .performanceMode: "performance-mode"
            case .routerHTTPPort: "router-http-port"
            case .routerHTTPSPort: "router-https-port"
            case .mailpitHTTPPort: "mailpit-http-port"
            case .mailpitHTTPSPort: "mailpit-https-port"
            case .instrumentationOptIn: "instrumentation-opt-in"
            case .projectTLD: "project-tld"
            case .routerBindAllInterfaces: "router-bind-all-interfaces"
            case .useHardenedImages: "use-hardened-images"
            case .shareDefaultProvider: "share-default-provider"
            }
        }
    }

    var isDirty: Bool { currentSnapshot != snapshot }

    /// Gates Save alongside `isDirty` (ADR-0014, Q16): an invalid port or TLD blocks Save outright
    /// rather than allowing a save with just a warning, consistent with `ProjectConfigState`.
    var isValid: Bool {
        isRouterHTTPPortValid && isRouterHTTPSPortValid && isMailpitHTTPPortValid && isMailpitHTTPSPortValid
            && arePortsDistinct && isProjectTLDValid
    }

    var isRouterHTTPPortValid: Bool { DDEVConfigValidation.isValidPort(routerHTTPPort) }
    var isRouterHTTPSPortValid: Bool { DDEVConfigValidation.isValidPort(routerHTTPSPort) }
    var isMailpitHTTPPortValid: Bool { DDEVConfigValidation.isValidPort(mailpitHTTPPort) }
    var isMailpitHTTPSPortValid: Bool { DDEVConfigValidation.isValidPort(mailpitHTTPSPort) }
    var isProjectTLDValid: Bool { DDEVConfigValidation.isValidTLD(projectTLD) }

    /// DDEV would otherwise fail to start with a port collision - checked here so the user sees it
    /// before Save, not after `ddev start`.
    var arePortsDistinct: Bool {
        let ports = [routerHTTPPort, routerHTTPSPort, mailpitHTTPPort, mailpitHTTPSPort]
        return Set(ports).count == ports.count
    }

    /// Whether any known project is currently running - gates the restart banner, matching
    /// `ProjectConfigState.isRunning`'s per-project equivalent.
    var hasRunningProjects: Bool { projectListing.projects.contains { $0.isRunning } }

    func load() async {
        await reloadFromSource()
        isLoading = false
    }

    /// Resets every live property back to `snapshot`, discarding the Draft without writing
    /// anything - synchronous, since there's nothing to re-fetch that isn't already in memory.
    func discardDraft() {
        performanceMode = snapshot.performanceMode
        routerHTTPPort = snapshot.routerHTTPPort
        routerHTTPSPort = snapshot.routerHTTPSPort
        mailpitHTTPPort = snapshot.mailpitHTTPPort
        mailpitHTTPSPort = snapshot.mailpitHTTPSPort
        instrumentationOptIn = snapshot.instrumentationOptIn
        projectTLD = snapshot.projectTLD
        routerBindAllInterfaces = snapshot.routerBindAllInterfaces
        useHardenedImages = snapshot.useHardenedImages
        shareDefaultProvider = snapshot.shareDefaultProvider
    }

    /// Sends only the fields that differ from `snapshot`, as flags on one batched
    /// `ddev config global` invocation (ADR-0013) - never one call per field. Reloads every field
    /// from source afterward regardless of success or failure.
    func save() async {
        guard isValid else { return }
        let dirtyFields = Field.allCases.filter(differsFromSnapshot)
        guard !dirtyFields.isEmpty else { return }
        let flags = Dictionary(uniqueKeysWithValues: dirtyFields.map { ($0.flagName, stringValue(for: $0)) })
        await operationLock.runSystemWide {
            () async throws(DDEVError) in try await self.ddev.setGlobalConfig(flags)
        }
        let succeeded = operationLock.systemWideError == nil
        errorMessage = operationLock.systemWideError?.localizedDescription
        await reloadFromSource()
        if succeeded {
            await projectListing.fetchProjects()
            showRestartBanner = true
        }
    }

    func resetPerformanceMode() async {
        await operationLock.runSystemWide {
            () async throws(DDEVError) in try await ddev.resetPerformanceMode()
        }
        errorMessage = operationLock.systemWideError?.localizedDescription
        await reloadFromSource()
    }

    private func reloadFromSource() async {
        do {
            let config = try await ddev.fetchGlobalConfig()
            performanceMode = config.performanceMode
            routerHTTPPort = config.routerHTTPPort
            routerHTTPSPort = config.routerHTTPSPort
            mailpitHTTPPort = config.mailpitHTTPPort
            mailpitHTTPSPort = config.mailpitHTTPSPort
            instrumentationOptIn = config.instrumentationOptInEnabled
            projectTLD = config.projectTLD
            routerBindAllInterfaces = config.routerBindAllInterfacesEnabled
            useHardenedImages = config.useHardenedImagesEnabled
            shareDefaultProvider = config.shareDefaultProvider
            snapshot = currentSnapshot
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var currentSnapshot: Snapshot {
        Snapshot(
            performanceMode: performanceMode, routerHTTPPort: routerHTTPPort, routerHTTPSPort: routerHTTPSPort,
            mailpitHTTPPort: mailpitHTTPPort, mailpitHTTPSPort: mailpitHTTPSPort, instrumentationOptIn: instrumentationOptIn,
            projectTLD: projectTLD, routerBindAllInterfaces: routerBindAllInterfaces, useHardenedImages: useHardenedImages,
            shareDefaultProvider: shareDefaultProvider
        )
    }

    private func differsFromSnapshot(_ field: Field) -> Bool {
        switch field {
        case .performanceMode: performanceMode != snapshot.performanceMode
        case .routerHTTPPort: routerHTTPPort != snapshot.routerHTTPPort
        case .routerHTTPSPort: routerHTTPSPort != snapshot.routerHTTPSPort
        case .mailpitHTTPPort: mailpitHTTPPort != snapshot.mailpitHTTPPort
        case .mailpitHTTPSPort: mailpitHTTPSPort != snapshot.mailpitHTTPSPort
        case .instrumentationOptIn: instrumentationOptIn != snapshot.instrumentationOptIn
        case .projectTLD: projectTLD != snapshot.projectTLD
        case .routerBindAllInterfaces: routerBindAllInterfaces != snapshot.routerBindAllInterfaces
        case .useHardenedImages: useHardenedImages != snapshot.useHardenedImages
        case .shareDefaultProvider: shareDefaultProvider != snapshot.shareDefaultProvider
        }
    }

    private func stringValue(for field: Field) -> String {
        switch field {
        case .performanceMode: performanceMode
        case .routerHTTPPort: routerHTTPPort
        case .routerHTTPSPort: routerHTTPSPort
        case .mailpitHTTPPort: mailpitHTTPPort
        case .mailpitHTTPSPort: mailpitHTTPSPort
        case .instrumentationOptIn: instrumentationOptIn ? "true" : "false"
        case .projectTLD: projectTLD
        case .routerBindAllInterfaces: routerBindAllInterfaces ? "true" : "false"
        case .useHardenedImages: useHardenedImages ? "true" : "false"
        case .shareDefaultProvider: shareDefaultProvider
        }
    }
}
