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

    init(ddev: any GlobalConfigExecuting) {
        self.ddev = ddev
    }

    /// One entry per text field committed on blur/Enter - kept here rather than as loose strings
    /// so the view's focus-change handler can't typo a flag name.
    enum TextField: CaseIterable {
        case routerHTTPPort, routerHTTPSPort, mailpitHTTPPort, mailpitHTTPSPort, projectTLD

        var flagName: String {
            switch self {
            case .routerHTTPPort: "router-http-port"
            case .routerHTTPSPort: "router-https-port"
            case .mailpitHTTPPort: "mailpit-http-port"
            case .mailpitHTTPSPort: "mailpit-https-port"
            case .projectTLD: "project-tld"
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

    func apply(flag: String, value: String) async {
        do {
            try await ddev.setGlobalConfig(flag: flag, value: value)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func commit(_ field: TextField) async {
        let value = switch field {
        case .routerHTTPPort: routerHTTPPort
        case .routerHTTPSPort: routerHTTPSPort
        case .mailpitHTTPPort: mailpitHTTPPort
        case .mailpitHTTPSPort: mailpitHTTPSPort
        case .projectTLD: projectTLD
        }
        await apply(flag: field.flagName, value: value)
    }

    func resetPerformanceMode() async {
        do {
            try await ddev.resetPerformanceMode()
            performanceMode = "none"
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
