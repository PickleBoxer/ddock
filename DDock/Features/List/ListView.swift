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
        .operationErrorAlert(store.operationTracker)
        .operationErrorAlert(store.maintenanceOperationTracker)
        .deleteProjectConfirmation($pendingDelete, store: store)
    }

    @ViewBuilder
    private func rowMenu(for project: DDEVProjectRecord) -> some View {
        ProjectActionMenu.rowMenu(
            for: project, store: store, openInError: $openInError, pendingDelete: $pendingDelete,
            onSelectDetail: { openProjectDetail(project) }
        )
    }

    /// Padding lives inside each label - `.accessoryBar`'s hover background wraps the label's own
    /// bounds, so padding outside the button would never grow the hit zone.
    @ViewBuilder
    private func rowActions(for project: DDEVProjectRecord) -> some View {
        HStack(spacing: 0) {
            rowActionButton(title: "Project Info", systemImage: "info.circle") {
                openProjectDetail(project)
            }
            rowActionButton(title: "Open in Terminal", systemImage: "terminal") {
                Task { await OpenInActionSet.perform(.terminal, approot: project.approot, openInError: $openInError) }
            }
            rowActionButton(title: "Open in Finder", systemImage: "folder") {
                Task { await OpenInActionSet.perform(.finder, approot: project.approot, openInError: $openInError) }
            }
            rowActionButton(title: "Open in Editor", systemImage: "chevron.left.forwardslash.chevron.right") {
                Task { await OpenInActionSet.perform(.editor, approot: project.approot, openInError: $openInError) }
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

    @ViewBuilder
    private var content: some View {
        if store.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = store.error {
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
                        Task { await store.fetchProjects() }
                    }
                }
            }
        } else if store.projects.isEmpty {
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
        } else if filteredProjects.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            Table(of: DDEVProjectRecord.self, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Status", sortUsing: KeyPathComparator(\.status.sortRank)) { project in
                    Group {
                        if store.operationTracker.isPending(project.id) {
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
            // Highlighting a row (click or arrow keys) and opening its Detail window are separate
            // signals - opening used to hang off `selection` itself, so arrow-key navigation opened
            // a window on every keystroke. Return commits the highlighted row, matching Finder/Mail/
            // Xcode's navigator convention; the "Project Info" row action remains the click path.
            .onKeyPress(.return) {
                guard let selection, let project = sortedProjects.first(where: { $0.id == selection }) else {
                    return .ignored
                }
                openProjectDetail(project)
                return .handled
            }
        }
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
