import AppKit
import SwiftUI

/// `store` is shared, injected state, so this view and the menu-bar panel both read and refresh
/// the same data.
struct ListView: View {
    let store: ProjectListStore
    @Environment(\.openWindow) private var openWindow
    @State private var searchText = ""
    @State private var openInError: LaunchError?
    @State private var pendingDelete: DDEVProjectRecord.ID?
    @State private var selection: DDEVProjectRecord.ID? = nil
    @State private var sortOrder = [KeyPathComparator(\DDEVProjectRecord.name)]
    /// Separate from `store.isRefreshing`, which is also true for background fetches - this spins
    /// only for the button's own tap.
    @State private var isManualRefreshing = false

    private var filteredProjects: [DDEVProjectRecord] {
        guard !searchText.isEmpty else { return store.projects }
        return store.projects.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
                || ($0.primaryURL?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    private var sortedProjects: [DDEVProjectRecord] {
        filteredProjects.sorted(using: sortOrder)
    }

    var body: some View {
        NavigationStack {
            ListContent(
                store: store, searchText: searchText, selection: $selection, sortOrder: $sortOrder,
                openInError: $openInError, pendingDelete: $pendingDelete, onSelectDetail: openProjectDetail
            )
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
                            await store.fetchProjects()
                            isManualRefreshing = false
                        }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                            .symbolEffect(.rotate, options: .repeating, isActive: isManualRefreshing)
                    }
                    .disabled(store.isRefreshing)
                    .help("Refresh")
                }
            }
        }
        .openInErrorAlert($openInError)
        .deleteProjectConfirmation($pendingDelete, store: store)
    }

    private func openProjectDetail(_ project: DDEVProjectRecord) {
        openWindow(value: project.id)
        NSApp.activateAfterOpeningWindow()
    }

    /// The picked folder isn't added to `ProjectFoldersStore` - `ddev list` finds configured
    /// projects regardless. The terminal signals nothing back, so a manual Refresh surfaces it.
    @MainActor
    private func addProject() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Configure"
        panel.directoryURL = ProjectFoldersStore.projectFolders.first.map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }

        guard panel.runModal() == .OK, let url = panel.urls.first else { return }
        Task {
            await $openInError.capturingError { () async throws(LaunchError) in
                try await TerminalLauncher.open(runningCommand: DDEVTerminalCommand.config, at: url.path)
            }
        }
    }
}

/// Routes between loading/error/empty/search-empty/table states. Split out of `ListView.body` so
/// the `Table`'s large generic signature (see `ProjectsTable`) isn't compounded with `ListView`'s
/// own `NavigationStack`/toolbar/alert-modifier type - each stays its own small, independently
/// cached view type instead of one combined mega-type.
private struct ListContent: View {
    let store: ProjectListStore
    let searchText: String
    @Binding var selection: DDEVProjectRecord.ID?
    @Binding var sortOrder: [KeyPathComparator<DDEVProjectRecord>]
    @Binding var openInError: LaunchError?
    @Binding var pendingDelete: DDEVProjectRecord.ID?
    let onSelectDetail: (DDEVProjectRecord) -> Void

    private var filteredProjects: [DDEVProjectRecord] {
        guard !searchText.isEmpty else { return store.projects }
        return store.projects.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
                || ($0.primaryURL?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    private var sortedProjects: [DDEVProjectRecord] {
        filteredProjects.sorted(using: sortOrder)
    }

    var body: some View {
        if store.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = store.error {
            ProjectListErrorView(error: error, onRetry: { Task { await store.fetchProjects() } })
        } else if store.projects.isEmpty {
            ProjectListEmptyView()
        } else if filteredProjects.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            ProjectsTable(
                store: store, projects: sortedProjects, selection: $selection, sortOrder: $sortOrder,
                openInError: $openInError, pendingDelete: $pendingDelete, onSelectDetail: onSelectDetail
            )
        }
    }
}

private struct ProjectListErrorView: View {
    let error: DDEVError
    let onRetry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Error Loading Projects", systemImage: error.symbolName)
        } description: {
            Text(error.localizedDescription)
        } actions: {
            switch error {
            case .notInstalled:
                Link("Install DDEV", destination: URL(string: "https://ddev.com/get-started/")!)
            case .invalidOutput, .commandFailed:
                Button("Retry", action: onRetry)
            }
        }
    }
}

private struct ProjectListEmptyView: View {
    var body: some View {
        ContentUnavailableView {
            Label {
                Text("No Projects")
            } icon: {
                Image("logo-ddev")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 48, height: 48)
                    .foregroundStyle(.secondary)
            }
        } description: {
            Text("DDEV projects will appear here once you have some set up.")
        }
    }
}

/// The projects table itself, isolated in its own type - its `Table<DDEVProjectRecord, ...>`
/// generic signature (five columns, a context menu, per-row actions) is by far the most complex
/// type in this feature, so keeping it out of `ListView`/`ListContent`'s own types keeps their
/// SwiftUI Attribute Graph nodes and Swift generic-metadata cache entries small and reusable
/// instead of folding this table's full complexity into every ancestor's type.
private struct ProjectsTable: View {
    let store: ProjectListStore
    let projects: [DDEVProjectRecord]
    @Binding var selection: DDEVProjectRecord.ID?
    @Binding var sortOrder: [KeyPathComparator<DDEVProjectRecord>]
    @Binding var openInError: LaunchError?
    @Binding var pendingDelete: DDEVProjectRecord.ID?
    let onSelectDetail: (DDEVProjectRecord) -> Void

    var body: some View {
        Table(of: DDEVProjectRecord.self, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Status", sortUsing: KeyPathComparator(\.status.sortRank)) { project in
                ProjectStatusCell(project: project, isPending: store.operationLock.isLocked(project.id))
            }
            .width(36)

            TableColumn("Name", sortUsing: KeyPathComparator(\.name)) { project in
                ProjectNameCell(project: project)
            }

            TableColumn("Domain") { project in
                ProjectDomainCell(project: project)
            }

            TableColumn("Type", sortUsing: KeyPathComparator(\.type)) { project in
                ProjectTypeBadge(type: project.type, size: .compact)
            }
            .width(70)

            TableColumn("Actions") { project in
                ProjectRowActions(project: project, openInError: $openInError, onSelectDetail: onSelectDetail)
            }
            .width(148)
        } rows: {
            ForEach(projects) { project in
                TableRow(project)
                    .contextMenu {
                        // `.id(project.status)` forces this content to be rebuilt fresh whenever
                        // status changes, rather than reusing whatever `NSTableView` cached for
                        // this row's menu from an earlier state (see `ProjectRowContextMenu`'s doc
                        // comment) - `TableRow` itself doesn't conform to `View`, so this has to
                        // live on the menu content, not the row.
                        ProjectRowContextMenu(
                            project: project, store: store, openInError: $openInError, pendingDelete: $pendingDelete,
                            onSelectDetail: onSelectDetail
                        )
                        .id(project.status)
                    }
            }
        }
        .tint(.gray)
        .tableStyle(.bordered(alternatesRowBackgrounds: false))
        .scrollContentBackground(.hidden)
        // A plain SwiftUI `ForEach`, not attached inside a `TableColumn` cell - `Table` bridges its
        // rows onto `NSTableView`'s cell-reuse machinery (see `ProjectRowContextMenu`'s doc comment),
        // so a per-row `.alert` attached to a cell risks showing a stale project's error after a
        // reused cell scrolls into view. This background sibling keeps each alert's identity keyed
        // to `project.id` outside that reuse entirely, and only ever shows the one project's own
        // error rather than the lock's arbitrary `anyError` pick.
        .background {
            ForEach(projects) { project in
                Color.clear.operationErrorAlert(store.operationLock, for: project.id)
            }
        }
        // Highlighting a row (click or arrow keys) and opening its Detail window are separate
        // signals - opening used to hang off `selection` itself, so arrow-key navigation opened
        // a window on every keystroke. Return commits the highlighted row, matching Finder/Mail/
        // Xcode's navigator convention; the "Project Info" row action remains the click path.
        .onKeyPress(.return) {
            guard let selection, let project = projects.first(where: { $0.id == selection }) else {
                return .ignored
            }
            onSelectDetail(project)
            return .handled
        }
    }
}

private struct ProjectStatusCell: View {
    let project: DDEVProjectRecord
    let isPending: Bool

    var body: some View {
        Group {
            if isPending {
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
}

private struct ProjectNameCell: View {
    let project: DDEVProjectRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(project.name)
            Text(project.location)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }
}

private struct ProjectDomainCell: View {
    let project: DDEVProjectRecord

    var body: some View {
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
}

/// Padding lives inside each label - `.accessoryBar`'s hover background wraps the label's own
/// bounds, so padding outside the button would never grow the hit zone.
private struct ProjectRowActions: View {
    let project: DDEVProjectRecord
    @Binding var openInError: LaunchError?
    let onSelectDetail: (DDEVProjectRecord) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ProjectRowActionButton(title: "Project Info", systemImage: "info.circle") {
                onSelectDetail(project)
            }
            ProjectRowActionButton(title: "Open in Terminal", systemImage: "terminal") {
                Task { await OpenInActionSet.perform(.terminal, approot: project.approot, openInError: $openInError) }
            }
            ProjectRowActionButton(title: "Open in Finder", systemImage: "folder") {
                Task { await OpenInActionSet.perform(.finder, approot: project.approot, openInError: $openInError) }
            }
            ProjectRowActionButton(title: "Open in Editor", systemImage: "chevron.left.forwardslash.chevron.right") {
                Task { await OpenInActionSet.perform(.editor, approot: project.approot, openInError: $openInError) }
            }
        }
        .font(.body)
        .padding(.trailing, 8)
    }
}

private struct ProjectRowActionButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .padding(.horizontal, 4)
                .padding(.vertical, 10)
        }
        .buttonStyle(.accessoryBar)
        .help(title)
    }
}

/// Table's `TableRow(_:).contextMenu { }` is bridged onto `NSTableView`'s per-row menu/cell-reuse
/// machinery, which can hand back a menu built from a `project` value that's a render pass behind
/// live store state - unlike the menu-bar panel's plain hosted `.contextMenu`, which re-runs its
/// content closure on every ordinary SwiftUI body re-evaluation. Re-deriving from `store.projects`
/// here, rather than trusting the value the `ForEach` closure captured, guards against that
/// staleness regardless of exactly when AppKit decides to re-invoke this body.
private struct ProjectRowContextMenu: View {
    let project: DDEVProjectRecord
    let store: ProjectListStore
    @Binding var openInError: LaunchError?
    @Binding var pendingDelete: DDEVProjectRecord.ID?
    let onSelectDetail: (DDEVProjectRecord) -> Void

    var body: some View {
        let liveProject = store.projects.first { $0.id == project.id } ?? project
        ProjectActionMenu.rowMenu(
            for: liveProject, store: store, openInError: $openInError, pendingDelete: $pendingDelete,
            onSelectDetail: { onSelectDetail(liveProject) }
        )
    }
}

/// Display mapping kept out of `DDEVError` so the error type stays UI-agnostic.
extension DDEVError {
    var symbolName: String {
        switch self {
        case .notInstalled: "arrow.down.circle"
        case .invalidOutput, .commandFailed: "exclamationmark.triangle"
        }
    }
}

/// Display mapping kept out of `DDEVStatus` so the model stays UI-agnostic. `nonisolated` is
/// needed on the extension itself for `sortRank`'s `KeyPath` to stay `Sendable`.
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

    /// Most-active first; `DDEVStatus` itself has no inherent ordering.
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
