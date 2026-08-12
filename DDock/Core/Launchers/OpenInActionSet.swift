import SwiftUI

/// The "open in Terminal/Finder/Editor" action set, plus a running project's "Launch in Browser" -
/// shared by the list row's context menu, the menu-bar panel's context menu, and Project Detail's
/// quick-actions bar. Each caller renders `kinds(for:)` in its own shape; the gate and the launcher
/// calls behind each kind live here once.
enum OpenInActionSet {
    enum Kind: Identifiable {
        case browser(urlString: String)
        case terminal
        case finder
        case editor

        var id: String {
            switch self {
            case .browser: "browser"
            case .terminal: "terminal"
            case .finder: "finder"
            case .editor: "editor"
            }
        }

        var systemImage: String {
            switch self {
            case .browser: "safari"
            case .terminal: "terminal"
            case .finder: "folder"
            case .editor: "chevron.left.forwardslash.chevron.right"
            }
        }

        /// Full wording, for menu items.
        var menuTitle: String {
            switch self {
            case .browser: "Launch in Browser"
            case .terminal: "Open in Terminal"
            case .finder: "Open in Finder"
            case .editor: "Open in Editor"
            }
        }

        /// Short wording, for icon/caption button bars.
        var shortTitle: String {
            switch self {
            case .browser: "Launch in Browser"
            case .terminal: "Terminal"
            case .finder: "Finder"
            case .editor: "Editor"
            }
        }
    }

    /// Browser only offered for a running project with a non-empty `primaryURL`.
    static func kinds(for project: any DDEVProjectSummary) -> [Kind] {
        var kinds: [Kind] = []
        if project.isRunning, let url = project.primaryURL, !url.isEmpty {
            kinds.append(.browser(urlString: url))
        }
        kinds.append(.terminal)
        kinds.append(.finder)
        kinds.append(.editor)
        return kinds
    }

    static func perform(_ kind: Kind, approot: String, openInError: Binding<LaunchError?>) {
        switch kind {
        case .browser(let urlString):
            WorkspaceLauncher.openInBrowser(urlString: urlString)
        case .terminal:
            openInError.capturingError { () throws(LaunchError) in try TerminalLauncher.open(path: approot) }
        case .finder:
            WorkspaceLauncher.openInFinder(path: approot)
        case .editor:
            openInError.capturingError { () throws(LaunchError) in try EditorLauncher.open(path: approot) }
        }
    }

    @ViewBuilder
    static func menuItems(for project: any DDEVProjectSummary, openInError: Binding<LaunchError?>) -> some View {
        ForEach(kinds(for: project)) { kind in
            Button(kind.menuTitle, systemImage: kind.systemImage) {
                perform(kind, approot: project.approot, openInError: openInError)
            }
        }
    }

    /// Icon-over-caption buttons, laid out as an `HStack` - the shape Project Detail's quick-actions
    /// bar uses.
    @ViewBuilder
    static func labeledButtons(for project: any DDEVProjectSummary, openInError: Binding<LaunchError?>) -> some View {
        ForEach(kinds(for: project)) { kind in
            Button {
                perform(kind, approot: project.approot, openInError: openInError)
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: kind.systemImage)
                        .font(.title3)
                    Text(kind.shortTitle)
                        .font(.caption2)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
        }
    }
}
