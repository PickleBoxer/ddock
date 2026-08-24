import AppKit
import SwiftUI

/// `store` is shared, injected state, so a list-triggered lifecycle action can refresh this same
/// project's detail wherever it's shown.
struct ProjectDetailView: View {
    let store: ProjectDetailStore
    let addonStore: AddonStore
    let ddev: any ProjectConfigExecuting
    let projectName: String
    @Environment(\.dismiss) private var dismiss
    @State private var openInError: LaunchError?
    @State private var pendingDelete: DDEVProjectRecord.ID?
    @State private var isPresentingProjectConfig = false
    /// Separate from `store.isRefreshingDetail(for:)`, which is also true for background fetches -
    /// this spins only for the button's own tap.
    @State private var isManualRefreshing = false
    /// Drives `ProjectQuickConnectToolbarGroup`'s adaptive icon count as the window resizes.
    @State private var windowWidth: CGFloat = 0

    /// Present as soon as the list wave knows this project, so this window never has to start on a
    /// blank screen - `describeWave`-dependent rows/sections gate on that individually instead.
    private var project: DDEVProjectRecord? {
        store.detail(for: projectName)
    }

    var body: some View {
        NavigationStack {
            ProjectDetailContent(
                projectName: projectName, project: project, store: store, addonStore: addonStore,
                pendingDelete: $pendingDelete, isPresentingProjectConfig: $isPresentingProjectConfig
            )
            .navigationTitle(projectName)
            .navigationSubtitle(project?.status.displayName ?? "")
            .navigationDestination(for: ProjectDetailDestination.self) { destination in
                ProjectDetailDestinationRouter(projectName: projectName, project: project, store: store, destination: destination)
            }
            .sheet(isPresented: $isPresentingProjectConfig) {
                if let project {
                    ProjectConfigView(
                        projectName: projectName, approot: project.approot, ddev: ddev, store: store,
                        shareProviderAvailability: store.shareProviderAvailability
                    )
                }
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
                if let project {
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                    ToolbarItemGroup(placement: .primaryAction) {
                        ProjectLifecycleButtons(projectName: projectName, store: store, isRunning: project.isRunning)
                    }
                    ToolbarItem(placement: .principal) {
                        ProjectQuickConnectToolbarGroup(
                            project: project, windowWidth: windowWidth, store: store, openInError: $openInError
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
            if let project, project.isRunning {
                await store.fetchXdebugStatus(for: projectName, approot: project.approot)
            }
        }
        // Covers both a freshly-opened window (flag already set before this view's first
        // appearance, so only the immediate check fires) and an already-open one Finder Sync's
        // delete hand-off just brought to the front (the flag flips while `onChange` is watching).
        .task(id: projectName) { adoptPendingFinderDelete() }
        .onChange(of: store.pendingFinderDelete) { _, _ in adoptPendingFinderDelete() }
        .refreshOnAppActivation(ifKeyWindowTitle: projectName) { await store.fetchDetail(for: projectName) }
        .openInErrorAlert($openInError)
        .operationErrorAlert(store.operationLock, for: projectName)
        .deleteProjectConfirmation($pendingDelete, store: store)
        // `deleteProjectConfirmation`'s own action already fires the delete; once the project
        // drops out of the store, this window has nothing left to show, so it closes itself.
        // `store.detail(for:)` is a direct dictionary lookup - not `store.projects.contains(...)`,
        // which would rebuild and copy the *entire* project array (every project's full record,
        // describe wave included) on every single render just to check this one project.
        .onChange(of: store.detail(for: projectName) == nil) { _, noLongerExists in
            if noLongerExists { dismiss() }
        }
    }

    private func adoptPendingFinderDelete() {
        guard store.pendingFinderDelete == projectName else { return }
        store.pendingFinderDelete = nil
        pendingDelete = projectName
    }
}

/// Gated by `isRunning` - DDEV tolerates a redundant call, but there's no reason to offer one.
private struct ProjectLifecycleButtons: View {
    let projectName: String
    let store: ProjectDetailStore
    let isRunning: Bool

    var body: some View {
        if store.operationLock.isLocked(projectName) {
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
}

/// Routes between the loaded form, loading spinner, and error states. Split out of
/// `ProjectDetailView.body` so the `Form`'s section/row tree - `ProjectDetailRowsSection` alone
/// composes half a dozen conditionally-shown row types - doesn't compound into the same type as
/// `ProjectDetailView`'s own `NavigationStack`/toolbar/alert-modifier stack.
private struct ProjectDetailContent: View {
    let projectName: String
    let project: DDEVProjectRecord?
    let store: ProjectDetailStore
    let addonStore: AddonStore
    @Binding var pendingDelete: DDEVProjectRecord.ID?
    @Binding var isPresentingProjectConfig: Bool

    var body: some View {
        if let project {
            Form {
                Section {
                    ProjectIdentityCard(projectName: projectName, project: project)
                }

                Section {
                    ProjectDetailRowsSection(projectName: projectName, project: project, addonStore: addonStore)
                }

                // Not gated on `project.describeWave != nil` - only `XHGuiToggleRow` actually reads
                // it (and shows its own loading spinner while doing so); Xdebug's value comes from
                // a separate `xdebugStatus` load, and Config/Mailpit need no fetched data at all,
                // so gating the whole section on the describe wave just delayed rows that were
                // already ready to show.
                Section {
                    XdebugToggleRow(projectName: projectName, project: project, store: store)
                    XHGuiToggleRow(projectName: projectName, project: project, store: store)
                    ProjectConfigRow(isLocked: store.operationLock.isLocked(projectName)) { isPresentingProjectConfig = true }
                    if let mailpitURL = project.mailpitHTTPSURL ?? project.mailpitURL {
                        MailpitLinkRow(url: mailpitURL, isRunning: project.isRunning)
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
            ProjectDetailErrorView(error: error, onRetry: { Task { await store.fetchDetail(for: projectName) } })
        }
    }
}

private struct ProjectDetailErrorView: View {
    let error: DDEVError
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text("Error Loading Details")
                .font(.headline)
                .foregroundStyle(Theme.Colors.error)
            Text(error.localizedDescription)
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Retry", action: onRetry)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Every project has all three rows, so the labels render immediately; only the trailing
/// value waits on the describe wave. Database/URLs can still turn out absent once loaded, in
/// which case the row simply drops out rather than resolving to a value.
private struct ProjectDetailRowsSection: View {
    let projectName: String
    let project: DDEVProjectRecord
    let addonStore: AddonStore

    var body: some View {
        NavigationLink(value: ProjectDetailDestination.servicesList) {
            ServicesSummaryRow(services: project.describeWave?.services)
        }
        .disabled(project.describeWave == nil)

        if let describeWave = project.describeWave {
            if let db = describeWave.databaseInfo {
                NavigationLink(value: ProjectDetailDestination.database) {
                    DatabaseSummaryRow(databaseType: db.databaseType)
                }
            }
        } else {
            ProjectDetailRow(icon: "cylinder.fill", tint: .orange, title: "Database") {
                ProgressView().controlSize(.small)
            }
        }

        if let describeWave = project.describeWave {
            if !describeWave.urls.isEmpty {
                NavigationLink(value: ProjectDetailDestination.urls) {
                    URLsSummaryRow(count: describeWave.urls.count)
                }
            }
        } else {
            ProjectDetailRow(icon: "network", tint: .blue, title: "URLs") {
                ProgressView().controlSize(.small)
            }
        }

        AddonsRow(projectName: projectName, addonStore: addonStore)
    }
}

/// A `Button`, not a `NavigationLink` - this opens the separate singleton Add-ons window
/// rather than pushing a destination. No add-on state is fetched/cached here; the launcher
/// only hands off which project the Add-ons window should pre-select.
private struct AddonsRow: View {
    let projectName: String
    let addonStore: AddonStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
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
}

private struct ProjectDetailDestinationRouter: View {
    let projectName: String
    let project: DDEVProjectRecord?
    let store: ProjectDetailStore
    let destination: ProjectDetailDestination

    var body: some View {
        if let project, let describeWave = project.describeWave {
            switch destination {
            case .service(let name):
                if let service = describeWave.services[name] {
                    ServiceDetailView(
                        projectName: projectName,
                        name: name,
                        service: service,
                        allServiceNames: Array(describeWave.services.keys)
                    )
                }
            case .servicesList:
                ServicesListView(projectName: projectName, services: describeWave.services)
            case .database:
                if let db = describeWave.databaseInfo {
                    DatabaseDetailView(db: db, projectName: projectName, approot: project.approot, store: store)
                }
            case .urls:
                ProjectURLsDetailView(projectName: projectName, urls: describeWave.urls)
            }
        }
    }
}
