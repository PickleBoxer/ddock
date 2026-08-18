import AppKit
import SwiftUI

/// `store` is shared, injected state, so a list-triggered lifecycle action can refresh this same
/// project's detail wherever it's shown.
struct ProjectDetailView: View {
    let store: any ProjectListing & ProjectDetailCaching & ProjectLifecycleControlling & DatabaseManaging & ProjectMaintaining
    let addonStore: AddonStore
    let projectName: String
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @State private var openInError: LaunchError?
    @State private var pendingDelete: DDEVProject.ID?
    /// Separate from `store.isRefreshingDetail(for:)`, which is also true for background fetches -
    /// this spins only for the button's own tap.
    @State private var isManualRefreshing = false
    /// Drives `ProjectQuickConnectToolbarGroup`'s adaptive icon count as the window resizes.
    @State private var windowWidth: CGFloat = 0

    /// Prefers the full `describe` payload once loaded; falls back to the summary already known
    /// from the list, so this window never has to start on a blank screen.
    private var knownSummary: (any DDEVProjectSummary)? {
        if let detail = store.detail(for: projectName) { return detail }
        return store.projects.first(where: { $0.id == projectName })
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(projectName)
                .navigationSubtitle(knownSummary?.status.displayName ?? "")
                .navigationDestination(for: ProjectDetailDestination.self) { destination in
                    destinationView(for: destination)
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task {
                                isManualRefreshing = true
                                await store.fetchDetail(for: projectName)
                                isManualRefreshing = false
                            }
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                                .symbolEffect(.rotate, options: .repeating, isActive: isManualRefreshing)
                        }
                        .disabled(store.isRefreshingDetail(for: projectName))
                        .help("Refresh")
                    }
                    if let knownSummary {
                        ToolbarSpacer(.fixed, placement: .primaryAction)
                        ToolbarItemGroup(placement: .primaryAction) {
                            lifecycleButtons(isRunning: knownSummary.isRunning)
                        }
                    }
                    if let knownSummary {
                        ToolbarItem(placement: .principal) {
                            ProjectQuickConnectToolbarGroup(
                                summary: knownSummary, windowWidth: windowWidth, store: store, openInError: $openInError
                            )
                        }
                    }
                }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            windowWidth = newWidth
        }
        .task(id: projectName) {
            await store.fetchDetail(for: projectName)
        }
        // `ddev xdebug status` itself silently auto-starts a stopped project, so this must not
        // fire just because the window opened while it's stopped.
        .task(id: projectName) {
            if let approot = knownSummary?.approot, knownSummary?.isRunning == true {
                await store.fetchXdebugStatus(for: projectName, approot: approot)
            }
        }
        // Covers both a freshly-opened window (flag already set before this view's first
        // appearance, so only the immediate check fires) and an already-open one Finder Sync's
        // delete hand-off just brought to the front (the flag flips while `onChange` is watching).
        .task(id: projectName) { adoptPendingFinderDelete() }
        .onChange(of: store.pendingFinderDelete) { _, _ in adoptPendingFinderDelete() }
        .refreshOnAppActivation { await store.fetchDetail(for: projectName) }
        .openInErrorAlert($openInError)
        .operationErrorAlert(store.operationTracker, for: projectName)
        .operationErrorAlert(store.maintenanceOperationTracker)
        .deleteProjectConfirmation($pendingDelete, store: store)
        // `deleteProjectConfirmation`'s own action already fires the delete; once the project
        // drops out of the list, this window has nothing left to show, so it closes itself.
        .onChange(of: store.projects.contains(where: { $0.id == projectName })) { _, stillExists in
            if !stillExists { dismiss() }
        }
    }

    private func adoptPendingFinderDelete() {
        guard store.pendingFinderDelete == projectName else { return }
        store.pendingFinderDelete = nil
        pendingDelete = projectName
    }

    /// Gated by `isRunning` - DDEV tolerates a redundant call, but there's no reason to offer one.
    @ViewBuilder
    private func lifecycleButtons(isRunning: Bool) -> some View {
        if store.operationTracker.isPending(projectName) {
            Button {
            } label: {
                ProgressView()
                    .controlSize(.small)
            }
            .disabled(true)
        } else if isRunning {
            Button {
                Task { await store.stop(for: projectName) }
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .tint(Theme.Colors.error)
            .help("Stop")

            Button {
                Task { await store.restart(for: projectName) }
            } label: {
                Label("Restart", systemImage: "arrow.triangle.2.circlepath")
            }
            .tint(Theme.Colors.caution)
            .help("Restart")
        } else {
            Button {
                Task { await store.start(for: projectName) }
            } label: {
                Label("Start", systemImage: "play.fill")
            }
            .tint(Theme.Colors.success)
            .help("Start")
        }
    }

    @ViewBuilder
    private var content: some View {
        Group {
            if let knownSummary {
                Form {
                    Section {
                        ProjectIdentityCard(
                            projectName: projectName, summary: knownSummary, detail: store.detail(for: projectName)
                        )
                    }

                    Section {
                        detailRows(detail: store.detail(for: projectName))
                    }

                    if let detail = store.detail(for: projectName) {
                        Section {
                            XdebugToggleRow(projectName: projectName, detail: detail, store: store)
                            XHGuiToggleRow(projectName: projectName, detail: detail, store: store)
                            ShareProviderRow(projectName: projectName, approot: detail.approot, store: store)
                            if let mailpitURL = detail.mailpitHTTPSURL ?? detail.mailpitURL {
                                MailpitLinkRow(url: mailpitURL, isRunning: detail.isRunning)
                            }
                        }
                    }

                    // Moved out of the toolbar - rarely used, so it doesn't need permanent
                    // one-click real estate; a scroll away at the bottom of the page instead.
                    Section {
                        LabeledActionRow(
                            title: "Delete Project",
                            description: "Removes its containers and configuration. A database snapshot is created first.",
                            buttonLabel: "Delete",
                            role: .destructive,
                            isPending: false,
                            action: { pendingDelete = projectName }
                        )
                    }
                }
                .formStyle(.grouped)
            } else if store.isLoadingDetail(for: projectName) {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = store.detailError(for: projectName) {
                VStack(spacing: 8) {
                    Text("Error Loading Details")
                        .font(.headline)
                        .foregroundStyle(Theme.Colors.error)
                    Text(error.localizedDescription)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        Task { await store.fetchDetail(for: projectName) }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// Every project has all three rows, so the labels render immediately; only the trailing
    /// value waits on `describe`. Database/URLs can still turn out absent once loaded, in which
    /// case the row simply drops out rather than resolving to a value.
    /// Every project has all three rows, so the labels render immediately; only the trailing
    /// value waits on `describe`. Database/URLs can still turn out absent once loaded, in which
    /// case the row simply drops out rather than resolving to a value.
    @ViewBuilder
    private func detailRows(detail: DDEVProjectDetail?) -> some View {
        if let detail {
            NavigationLink(value: ProjectDetailDestination.servicesList) {
                ServicesSummaryRow(services: detail.services)
            }
        } else {
            ProjectDetailRow(icon: "square.stack.3d.up.fill", tint: .secondary, title: "Services") {
                ProgressView().controlSize(.small)
            }
        }

        if let detail {
            if let db = detail.databaseInfo {
                NavigationLink(value: ProjectDetailDestination.database) {
                    DatabaseSummaryRow(databaseType: db.databaseType)
                }
            }
        } else {
            ProjectDetailRow(icon: "cylinder.fill", tint: .orange, title: "Database") {
                ProgressView().controlSize(.small)
            }
        }

        if let detail {
            if !detail.urls.isEmpty {
                NavigationLink(value: ProjectDetailDestination.urls) {
                    URLsSummaryRow(count: detail.urls.count)
                }
            }
        } else {
            ProjectDetailRow(icon: "network", tint: .blue, title: "URLs") {
                ProgressView().controlSize(.small)
            }
        }

        addonsRow
    }

    /// A `Button`, not a `NavigationLink` - this opens the separate singleton Add-ons window
    /// rather than pushing a destination. No add-on state is fetched/cached here; the launcher
    /// only hands off which project the Add-ons window should pre-select.
    private var addonsRow: some View {
        Button {
            addonStore.pendingSelection = projectName
            openWindow(id: WindowID.addonManager)
            NSApp.activateAfterOpeningWindow()
        } label: {
            ProjectDetailRow(icon: "puzzlepiece.extension.fill", tint: .purple, title: "Add-ons") {
                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
                    .font(Theme.Typography.caption)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add-ons")
    }

    @ViewBuilder
    private func destinationView(for destination: ProjectDetailDestination) -> some View {
        if let detail = store.detail(for: projectName) {
            switch destination {
            case .service(let name):
                if let service = detail.services[name] {
                    ServiceDetailView(
                        projectName: projectName,
                        name: name,
                        service: service,
                        allServiceNames: Array(detail.services.keys)
                    )
                }
            case .servicesList:
                ServicesListView(projectName: projectName, services: detail.services)
            case .database:
                if let db = detail.databaseInfo {
                    DatabaseDetailView(db: db, projectName: projectName, approot: detail.approot, store: store)
                }
            case .urls:
                ProjectURLsDetailView(projectName: projectName, urls: detail.urls)
            }
        }
    }
}
