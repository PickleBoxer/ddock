import SwiftUI

/// The "open in Terminal/Finder/Editor" action set, plus a running project's "Launch in Browser" -
/// shared by the list row's context menu, the menu-bar panel's context menu, and Project Detail's
/// quick-actions bar. Each caller renders `kinds(for:)` in its own shape; the gate and the launcher
/// calls behind each kind live here once.
enum OpenInActionSet {
    enum Kind: Identifiable, Equatable {
        case browser(urlString: String)
        case terminal
        case sshContainer
        case finder
        case editor
        case shareTunnel

        var id: String {
            switch self {
            case .browser: "browser"
            case .terminal: "terminal"
            case .sshContainer: "sshContainer"
            case .finder: "finder"
            case .editor: "editor"
            case .shareTunnel: "shareTunnel"
            }
        }

        var systemImage: String {
            switch self {
            case .browser: "safari"
            case .terminal: "terminal"
            case .sshContainer: "shippingbox"
            case .finder: "folder"
            case .editor: "chevron.left.forwardslash.chevron.right"
            case .shareTunnel: "personalhotspot"
            }
        }

        /// Full wording, for menu items.
        var menuTitle: String {
            switch self {
            case .browser: "Launch in Browser"
            case .terminal: "Open in Terminal"
            case .sshContainer: "SSH into Web Container"
            case .finder: "Open in Finder"
            case .editor: "Open in Editor"
            case .shareTunnel: "Share via Tunnel"
            }
        }

        /// Short wording, for icon/caption button bars.
        var shortTitle: String {
            switch self {
            case .browser: "Launch in Browser"
            case .terminal: "Terminal"
            case .sshContainer: "SSH"
            case .finder: "Finder"
            case .editor: "Editor"
            case .shareTunnel: "Share"
            }
        }

        /// Browser and share are common enough to stay in a context menu's parent level; the rest
        /// collapse into an "Open In" submenu so the row's menu doesn't grow unbounded.
        var opensInSubmenu: Bool {
            switch self {
            case .browser, .shareTunnel: false
            case .terminal, .sshContainer, .finder, .editor: true
            }
        }

        /// Browser/SSH/share are dead (or, for SSH/share, silently auto-start the project) unless
        /// it's already running - disabled rather than hidden, so the action stays discoverable.
        /// Terminal/Finder/editor are host-side and don't touch `ddev` at all.
        var requiresRunning: Bool {
            switch self {
            case .browser, .sshContainer, .shareTunnel: true
            case .terminal, .finder, .editor: false
            }
        }

        /// Priority for Project Detail's adaptive quick-connect toolbar group - lower stays
        /// visible longest as the window narrows. `nil` means always in the overflow menu,
        /// regardless of width. Terminal stays longest; Browser drops first among the core four.
        var toolbarPriority: Int? {
            switch self {
            case .terminal: 0
            case .editor: 1
            case .finder: 2
            case .browser: 3
            case .sshContainer, .shareTunnel: nil
            }
        }
    }

    /// `primaryURL` is a static, config-derived address (`<name>.ddev.site`) present even when
    /// stopped - so browser is only omitted for lack of a configured URL at all, never for the
    /// project being stopped (that's `Kind.requiresRunning`'s job instead).
    static func kinds(for project: any DDEVProjectSummary) -> [Kind] {
        var kinds: [Kind] = []
        if let url = project.primaryURL, !url.isEmpty {
            kinds.append(.browser(urlString: url))
        }
        kinds.append(.terminal)
        kinds.append(.sshContainer)
        kinds.append(.finder)
        kinds.append(.editor)
        kinds.append(.shareTunnel)
        return kinds
    }

    static func perform(_ kind: Kind, approot: String, openInError: Binding<LaunchError?>) async {
        switch kind {
        case .browser(let urlString):
            WorkspaceLauncher.openInBrowser(urlString: urlString)
        case .terminal:
            await openInError.capturingError { () async throws(LaunchError) in try await TerminalLauncher.open(path: approot) }
        case .sshContainer:
            await openInError.capturingError { () async throws(LaunchError) in
                try await TerminalLauncher.open(runningCommand: DDEVTerminalCommand.ssh, at: approot)
            }
        case .finder:
            WorkspaceLauncher.openInFinder(path: approot)
        case .editor:
            await openInError.capturingError { () async throws(LaunchError) in try await EditorLauncher.open(path: approot) }
        case .shareTunnel:
            await openInError.capturingError { () async throws(LaunchError) in
                try await TerminalLauncher.open(runningCommand: DDEVTerminalCommand.share, at: approot)
            }
        }
    }

    /// The submenu's explicit ngrok/Cloudflared overrides - `perform(.shareTunnel...)` above stays
    /// the bare, provider-less default.
    static func performShareTunnel(provider: DDEVTerminalCommand.ShareProvider, approot: String, openInError: Binding<LaunchError?>) async {
        await openInError.capturingError { () async throws(LaunchError) in
            try await TerminalLauncher.open(runningCommand: provider.command, at: approot)
        }
    }

    /// Defaults to every kind; callers that split top-level vs. submenu items (see
    /// `Kind.opensInSubmenu`) pass their own filtered subset instead. Disabled items keep their
    /// title suffixed rather than hidden - context-menu items show no hover tooltip on macOS, so
    /// the reason has to live in the text itself.
    @ViewBuilder
    static func menuItems(
        for project: any DDEVProjectSummary, kinds: [Kind]? = nil, shareProviderAvailability: ShareProviderAvailability, openInError: Binding<LaunchError?>
    ) -> some View {
        ForEach(kinds ?? Self.kinds(for: project)) { kind in
            if kind == .shareTunnel {
                shareTunnelMenu(for: project, shareProviderAvailability: shareProviderAvailability, openInError: openInError)
            } else {
                let isDisabled = kind.requiresRunning && !project.isRunning
                Button(kind.menuTitle + (isDisabled ? RunningRequirement.menuTitleSuffix : ""), systemImage: kind.systemImage) {
                    Task { await perform(kind, approot: project.approot, openInError: openInError) }
                }
                .disabled(isDisabled)
            }
        }
    }

    /// A nested submenu instead of `.shareTunnel`'s single flat item, so the default action and its
    /// two explicit provider overrides all live under one entry. The default item's label stays
    /// generic - never showing the resolved provider - since the true resolution can depend on a
    /// per-project override this menu doesn't read.
    @ViewBuilder
    private static func shareTunnelMenu(
        for project: any DDEVProjectSummary, shareProviderAvailability: ShareProviderAvailability, openInError: Binding<LaunchError?>
    ) -> some View {
        let isDisabled = !project.isRunning
        Menu(Kind.shareTunnel.menuTitle + (isDisabled ? RunningRequirement.menuTitleSuffix : ""), systemImage: Kind.shareTunnel.systemImage) {
            Button(Kind.shareTunnel.menuTitle) {
                Task { await perform(.shareTunnel, approot: project.approot, openInError: openInError) }
            }
            ForEach(DDEVTerminalCommand.ShareProvider.allCases, id: \.self) { provider in
                let isAvailable = shareProviderAvailability.isAvailable(provider)
                Button(provider.menuTitle + (isAvailable ? "" : " (not installed)")) {
                    Task { await performShareTunnel(provider: provider, approot: project.approot, openInError: openInError) }
                }
                .disabled(!isAvailable)
            }
        }
        .disabled(isDisabled)
    }
}
