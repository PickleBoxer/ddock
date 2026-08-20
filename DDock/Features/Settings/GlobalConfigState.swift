import Foundation

/// Live state for the Global settings pane, backed by `ddev config global` rather than
/// `UserDefaults` - `load()` reads the current values, `apply(flag:value:)` writes one back.
/// Text fields commit on blur/Enter (driven by the view's `.onSubmit`/focus handling); toggles and
/// the performance-mode picker commit immediately via a custom `Binding` at the call site, mirroring
/// `SettingsView.swift`'s existing `launchAtLoginBinding` pattern - never via `.onChange(of:)`,
/// which would also fire (and re-apply the just-read value) when `load()` populates these same
/// properties on first appear.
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

    private let ddev: any GlobalConfigExecuting
    /// System-wide half of ADR-0011 - a global config write is mutually exclusive with every
    /// project lock in both directions.
    private let operationLock: ProjectOperationLock
    /// Refreshed after every successful global write - global router/port/TLD settings feed every
    /// project's computed List-wave URLs, and `ddev`'s own `list -j` is what recomputes them.
    private let projectListing: any ProjectListing

    init(ddev: any GlobalConfigExecuting, operationLock: ProjectOperationLock, projectListing: any ProjectListing) {
        self.ddev = ddev
        self.operationLock = operationLock
        self.projectListing = projectListing
    }

    /// One entry per settable field - kept here rather than as loose strings so no call site can
    /// typo a flag name, whether committed on blur/Enter (text fields, via `commit(_:)`) or
    /// immediately via a custom `Binding` (toggles/pickers).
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

    func load() async {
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
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    /// On failure, reverts only `field`'s own property from a fresh `fetchGlobalConfig()` -
    /// never the whole section, which would clobber any other field's in-progress unsubmitted edit.
    func apply(_ field: Field, value: String) async {
        await operationLock.runSystemWide {
            () async throws(DDEVError) in try await ddev.setGlobalConfig(flag: field.flagName, value: value)
        }
        if let error = operationLock.systemWideError {
            errorMessage = error.localizedDescription
            await revert(field)
        } else {
            errorMessage = nil
            await projectListing.fetchProjects()
        }
    }

    private func revert(_ field: Field) async {
        guard let config = try? await ddev.fetchGlobalConfig() else { return }
        switch field {
        case .performanceMode: performanceMode = config.performanceMode
        case .routerHTTPPort: routerHTTPPort = config.routerHTTPPort
        case .routerHTTPSPort: routerHTTPSPort = config.routerHTTPSPort
        case .mailpitHTTPPort: mailpitHTTPPort = config.mailpitHTTPPort
        case .mailpitHTTPSPort: mailpitHTTPSPort = config.mailpitHTTPSPort
        case .instrumentationOptIn: instrumentationOptIn = config.instrumentationOptInEnabled
        case .projectTLD: projectTLD = config.projectTLD
        case .routerBindAllInterfaces: routerBindAllInterfaces = config.routerBindAllInterfacesEnabled
        case .useHardenedImages: useHardenedImages = config.useHardenedImagesEnabled
        case .shareDefaultProvider: shareDefaultProvider = config.shareDefaultProvider
        }
    }

    func commit(_ field: Field) async {
        let value = switch field {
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
        await apply(field, value: value)
    }

    func resetPerformanceMode() async {
        await operationLock.runSystemWide {
            () async throws(DDEVError) in try await ddev.resetPerformanceMode()
        }
        if let error = operationLock.systemWideError {
            errorMessage = error.localizedDescription
        } else {
            performanceMode = "none"
            errorMessage = nil
        }
    }
}
