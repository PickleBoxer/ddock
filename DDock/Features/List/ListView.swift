import AppKit
import SwiftUI

/// `model` is shared, injected state - see `AppDelegate.projectsModel` - not owned here, so this
/// view and the menu bar's status preview both read/refresh the same data.
struct ListView: View {
    let model: ListModel
    @Environment(\.openWindow) private var openWindow
    @State private var searchText = ""
    @State private var openInError: OpenInServiceError?
    @State private var selection: DDEVProject.ID? = nil
    @State private var sortOrder = [KeyPathComparator(\DDEVProject.name)]
    /// Drives only the Refresh button's spin - `model.isRefreshing` is true for *any* in-flight
    /// fetch, including background ones (window open, app activation, a Start/Stop/Restart's
    /// follow-up refresh), so using it directly would spin the icon for those too. This is set
    /// solely by the button's own tap, so the animation reflects "I clicked this," not "a fetch
    /// happens to be running."
    @State private var isManualRefreshing = false

    private var filteredProjects: [DDEVProject] {
        guard !searchText.isEmpty else { return model.projects }
        return model.projects.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
                || ($0.primaryURL?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    private var sortedProjects: [DDEVProject] {
        filteredProjects.sorted(using: sortOrder)
    }

    var body: some View {
        NavigationStack {
            content
                .searchable(text: $searchText, placement: .toolbar, prompt: "Search Projects")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            addProject()
                        } label: {
                            Label("Add Project", systemImage: "plus")
                        }
                        .help("Add Project")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task {
                                isManualRefreshing = true
                                await model.fetchProjects()
                                isManualRefreshing = false
                            }
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                                .symbolEffect(.rotate, options: .repeating, isActive: isManualRefreshing)
                        }
                        .disabled(model.isRefreshing)
                        .help("Refresh")
                    }
                }
        }
        .alert(
            "Couldn't Complete Action",
            isPresented: Binding(
                get: { openInError != nil }, set: { if !$0 { openInError = nil } }),
            presenting: openInError
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.localizedDescription)
        }
        .alert(
            "Couldn't Complete Action",
            isPresented: Binding(
                get: { model.operationTracker.anyError != nil },
                set: { isPresented in
                    if !isPresented, let id = model.operationTracker.anyError?.id {
                        model.operationTracker.clearError(for: id)
                    }
                }),
            presenting: model.operationTracker.anyError?.error
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.localizedDescription)
        }
        // The Table's own selection is the one click target that spans an entire row - driving
        // navigation off it (rather than a per-column tap gesture) means clicking anywhere in a
        // row opens it, not just whichever column happens to have a gesture attached.
        .onChange(of: selection) { _, newValue in
            guard let newValue, let project = sortedProjects.first(where: { $0.id == newValue }) else { return }
            openProjectDetail(project)
        }
    }

    /// Lifecycle actions first, then the open-in group - same two places (this row menu and
    /// `ProjectDetailView`'s toolbar) as both feature sets independently establish. Gated by
    /// `isRunning`: DDEV itself handles a "redundant" call gracefully, but offering e.g. "Start"
    /// on an already-running project is a pointless action to surface.
    @ViewBuilder
    private func rowMenu(for project: DDEVProject) -> some View {
        lifecycleMenu(for: project)
        Divider()
        openInMenu(for: project)
        Divider()
        copyMenu(for: project)
    }

    @ViewBuilder
    private func lifecycleMenu(for project: DDEVProject) -> some View {
        let isPending = model.operationTracker.isPending(project.id)
        if project.isRunning {
            Button {
                Task { await model.stop(project) }
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .disabled(isPending)
            Button {
                Task { await model.restart(project) }
            } label: {
                Label("Restart", systemImage: "arrow.clockwise")
            }
            .disabled(isPending)
        } else {
            Button {
                Task { await model.start(project) }
            } label: {
                Label("Start", systemImage: "play.fill")
            }
            .disabled(isPending)
        }
    }

    /// Same order/copy as `ProjectDetailView`'s toolbar. Attached once per row via `TableRow`
    /// (the explicit-rows `Table(of:columns:rows:)` initializer), not duplicated per column - no
    /// persistent row highlight either, since plain `.contextMenu` dismisses its transient
    /// press-state the moment the menu closes, consistent with this table having no
    /// `selection:` binding (see `ListModel`/`ListView` docs).
    @ViewBuilder
    private func openInMenu(for project: DDEVProject) -> some View {
        if project.isRunning, let url = project.primaryURL, !url.isEmpty {
            Button {
                OpenInService.openInBrowser(urlString: url)
            } label: {
                Label("Launch in Browser", systemImage: "safari")
            }
        }
        Button {
            openInTerminal(path: project.approot)
        } label: {
            Label("Open in Terminal", systemImage: "terminal")
        }
        Button {
            OpenInService.openInFinder(path: project.approot)
        } label: {
            Label("Open in Finder", systemImage: "folder")
        }
        Button {
            openInEditor(path: project.approot)
        } label: {
            Label("Open in Editor", systemImage: "chevron.left.forwardslash.chevron.right")
        }
    }

    /// `location` (not `approot`) - the same shortened path already shown under the project name,
    /// so what's copied matches what's visible.
    @ViewBuilder
    private func copyMenu(for project: DDEVProject) -> some View {
        Button {
            copyToClipboard(project.location)
        } label: {
            Label("Copy Location", systemImage: "doc.on.doc")
        }
        if let url = project.primaryURL, !url.isEmpty {
            Button {
                copyToClipboard(url)
            } label: {
                Label("Copy Domain", systemImage: "doc.on.doc")
            }
        }
    }

    /// Same pattern as `DatabaseDetailView.copyToClipboard(_:)` - no shared clipboard utility
    /// exists yet for this one-liner.
    private func copyToClipboard(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    /// Same three Open-in actions as the row's context menu, plus Project Info (which the context
    /// menu omits since clicking the row already opens it) - visible without a right-click, for
    /// faster access to the most common actions. Icon-only: `.help()` supplies the tooltip since
    /// the label text is hidden. The padding lives *inside* each label, not chained on afterward -
    /// `.accessoryBar`'s hover/pressed background wraps whatever the label's own bounds are, so
    /// padding applied outside the button never grows the hit zone, only the layout space around it.
    @ViewBuilder
    private func rowActions(for project: DDEVProject) -> some View {
        HStack(spacing: 0) {
            rowActionButton(title: "Project Info", systemImage: "info.circle") {
                openProjectDetail(project)
            }
            rowActionButton(title: "Open in Terminal", systemImage: "terminal") {
                openInTerminal(path: project.approot)
            }
            rowActionButton(title: "Open in Finder", systemImage: "folder") {
                OpenInService.openInFinder(path: project.approot)
            }
            rowActionButton(title: "Open in Editor", systemImage: "chevron.left.forwardslash.chevron.right") {
                openInEditor(path: project.approot)
            }
        }
        .font(.body)
        .padding(.trailing, 8)
    }

    private func rowActionButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .padding(.horizontal, 4)
                .padding(.vertical, 10)
        }
        .buttonStyle(.accessoryBar)
        .help(title)
    }

    private func openProjectDetail(_ project: DDEVProject) {
        openWindow(value: project.id)
        NSApp.activateAfterOpeningWindow()
    }

    private func openInTerminal(path: String) {
        do {
            try OpenInService.openInTerminal(path: path)
        } catch {
            openInError = error
        }
    }

    private func openInEditor(path: String) {
        do {
            try OpenInService.openInEditor(path: path)
        } catch {
            openInError = error
        }
    }

    /// Starts the panel at the first configured project folder (`ProjectsPreferences`, the same
    /// list Settings and Finder Sync use) rather than adding the chosen folder to that list itself
    /// - `ddev list` (which `fetchProjects()` reads) already picks up any `ddev config`'d project
    /// regardless of `projectFolders`, so the two stay unrelated, same as everywhere else in the
    /// app. A manual Refresh is what surfaces the new project once `ddev config` finishes - there's
    /// no signal back from the external terminal to do that automatically.
    @MainActor
    private func addProject() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Configure"
        panel.directoryURL = ProjectsPreferences.projectFolders.first.map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }

        guard panel.runModal() == .OK, let url = panel.urls.first else { return }
        do {
            try OpenInService.openInTerminal(runningCommand: "ddev config", at: url.path)
        } catch {
            openInError = error
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.error {
            ContentUnavailableView {
                Label("Error Loading Projects", systemImage: error.symbolName)
            } description: {
                Text(error.localizedDescription)
            } actions: {
                switch error {
                case .notInstalled:
                    Link("Install DDEV", destination: URL(string: "https://ddev.com/get-started/")!)
                case .invalidOutput, .commandFailed:
                    Button("Retry") {
                        Task { await model.fetchProjects() }
                    }
                }
            }
        } else if model.projects.isEmpty {
            ContentUnavailableView(
                "No Projects",
                systemImage: "shippingbox",
                description: Text("DDEV projects will appear here once you have some set up.")
            )
        } else if filteredProjects.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            Table(of: DDEVProject.self, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Status", sortUsing: KeyPathComparator(\.status.sortRank)) { project in
                    Group {
                        if model.operationTracker.isPending(project.id) {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityLabel("Action in progress")
                        } else {
                            Image(systemName: project.status.symbolName)
                                .foregroundStyle(project.status.tint)
                                .font(.callout)
                                .accessibilityLabel(project.status.displayName)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .width(36)

                TableColumn("Name", sortUsing: KeyPathComparator(\.name)) { project in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(project.name)
                        Text(project.location)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }

                TableColumn("Domain") { project in
                    HStack(spacing: 4) {
                        if let url = project.primaryURL, !url.isEmpty {
                            if url.hasPrefix("https") {
                                Image(systemName: "lock.fill")
                                    .font(.caption2)
                                    .accessibilityLabel("Secure connection")
                            }
                            Text(url)
                        } else {
                            Text("–")
                        }
                    }
                    .foregroundStyle(.secondary)
                }

                TableColumn("Type", sortUsing: KeyPathComparator(\.type)) { project in
                    ProjectTypeBadge(type: project.type, size: .compact)
                }
                .width(70)

                TableColumn("Actions") { project in
                    rowActions(for: project)
                }
                .width(148)
            } rows: {
                ForEach(sortedProjects) { project in
                    TableRow(project)
                        .contextMenu { rowMenu(for: project) }
                }
            }
            .tint(.gray)
            .tableStyle(.bordered(alternatesRowBackgrounds: false))
            .scrollContentBackground(.hidden)
        }
    }
}

/// Display mapping shared with `ProjectsStatusView` - `DDEVServiceError` itself stays a plain,
/// UI-agnostic error type (see `DDEVService.swift`).
extension DDEVServiceError {
    var symbolName: String {
        switch self {
        case .notInstalled: "arrow.down.circle"
        case .invalidOutput, .commandFailed: "exclamationmark.triangle"
        }
    }
}

/// Display mapping shared with `ProjectsStatusView` - `DDEVStatus` itself stays a plain,
/// UI-agnostic Foundation model (see `DDEVProject.swift`). `nonisolated`: see `DDEVProject`'s own
/// comment - the type is `nonisolated`, but this extension is a separate declaration and needs
/// its own annotation for `sortRank`'s `KeyPath` to stay `Sendable`.
nonisolated extension DDEVStatus {
    var displayName: String {
        switch self {
        case .running: "Running"
        case .paused: "Paused"
        case .stopped: "Stopped"
        case .starting: "Starting"
        case .stopping: "Stopping"
        case .unknown: "Unknown"
        }
    }

    var symbolName: String {
        switch self {
        case .running: "checkmark.circle.fill"
        case .paused: "pause.circle.fill"
        case .stopped: "circle"
        case .starting, .stopping: "clock.fill"
        case .unknown: "questionmark.circle"
        }
    }

    var tint: Color {
        switch self {
        case .running: .green
        case .paused: .orange
        case .stopped: .secondary
        case .starting, .stopping: .blue
        case .unknown: .secondary
        }
    }

    /// For the Status column's sort order - most-active first, since `DDEVStatus` itself has no
    /// inherent ordering (it's decoded straight off `ddev describe`'s raw string).
    var sortRank: Int {
        switch self {
        case .running: 0
        case .starting: 1
        case .paused: 2
        case .stopping: 3
        case .stopped: 4
        case .unknown: 5
        }
    }
}

struct ProjectRow: View {
    let project: DDEVProject

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(project.isRunning ? Color.green : Color.secondary)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(project.name)
                    .font(.body)
                if let url = project.primaryURL, !url.isEmpty {
                    Text(url)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(project.location)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Text(project.type.uppercased())
                .font(Theme.Typography.badge)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Theme.Spacing.xs)
                .padding(.vertical, 2)
                .background(Theme.Colors.cardBackground)
                .clipShape(.rect(cornerRadius: Theme.Radius.sm))
        }
        .padding(.vertical, 2)
    }
}
