import AppKit
import SwiftUI

/// `store` is shared, injected state, so a list-triggered lifecycle action can refresh this same
/// project's detail wherever it's shown.
struct ProjectDetailView: View {
    let store: ProjectDetailStore
    let addonStore: AddonStore
    let ddev: any ProjectConfigExecuting & DDEVConfigValueSourcing
    let projectName: String
    @Environment(\.dismiss) private var dismiss
    @State private var openInError: LaunchError?
    @State private var pendingDelete: DDEVProjectRecord.ID?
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

    /// Sequences the describe wave first so `isRunning` reflects the freshest known state before
    /// deciding whether the status checks are safe to fire at all - `ddev xdebug status` silently
    /// auto-starts a stopped project.
    private func refreshEverything() async {
        await store.fetchDetail(for: projectName)
        guard let project = store.detail(for: projectName), project.isRunning else { return }
        await store.fetchXdebugStatus(for: projectName, approot: project.approot)
        await store.fetchXHGuiStatus(for: projectName, approot: project.approot)
        await store.fetchXhprofStatus(for: projectName, approot: project.approot)
    }

    var body: some View {
        NavigationStack {
            ProjectDetailContent(projectName: projectName, project: project, store: store)
            .navigationTitle(projectName)
            .navigationSubtitle(project?.status.displayName ?? "")
            .navigationDestination(for: ProjectDetailDestination.self) { destination in
                ProjectDetailDestinationRouter(
                    projectName: projectName, project: project, ddev: ddev, store: store, addonStore: addonStore,
                    pendingDelete: $pendingDelete, destination: destination)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task {
                            isManualRefreshing = true
                            await refreshEverything()
                            isManualRefreshing = false
                        }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                            .symbolEffect(
                                .rotate, options: .repeating, isActive: isManualRefreshing)
                    }
                    .disabled(store.isRefreshingDetail(for: projectName))
                    .help("Refresh")
                }
                if let project {
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                    ToolbarItemGroup(placement: .primaryAction) {
                        ProjectLifecycleButtons(
                            projectName: projectName, store: store, isRunning: project.isRunning
                        )
                    }
                    ToolbarItem(placement: .principal) {
                        ProjectQuickConnectToolbarGroup(
                            project: project, windowWidth: windowWidth, store: store,
                            openInError: $openInError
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
        // Same caution as above, for `ddev xhgui status`/`ddev xhprof status`. Both fire
        // unconditionally rather than waiting on `describeWave.xhprofMode` (loaded separately by
        // the `fetchDetail` task above) to know which one `ProfilingToggleRow` will use - one extra
        // cheap command is simpler than coordinating across independent `.task`s.
        .task(id: projectName) {
            if let project, project.isRunning {
                await store.fetchXHGuiStatus(for: projectName, approot: project.approot)
            }
        }
        .task(id: projectName) {
            if let project, project.isRunning {
                await store.fetchXhprofStatus(for: projectName, approot: project.approot)
            }
        }
        // Covers both a freshly-opened window (flag already set before this view's first
        // appearance, so only the immediate check fires) and an already-open one Finder Sync's
        // delete hand-off just brought to the front (the flag flips while `onChange` is watching).
        .task(id: projectName) { adoptPendingFinderDelete() }
        .onChange(of: store.pendingFinderDelete) { _, _ in adoptPendingFinderDelete() }
        .refreshOnAppActivation(ifKeyWindowTitle: projectName) {
            await refreshEverything()
        }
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

    var body: some View {
        if let project {
            Form {
                Section {
                    ProjectIdentityCard(projectName: projectName, project: project)
                }

                // The glance page: Services/Database/URLs (how the project's running) plus
                // Mailpit (checked constantly during day-to-day development) - everything less
                // frequently used lives one click away on `.advanced` instead, per the
                // project-detail-redesign-v2 decision.
                Section {
                    ProjectDetailRowsSection(projectName: projectName, project: project)
                    MailpitLinkRow(
                        approot: project.approot, isRunning: project.isRunning, store: store)
                }

                Section {
                    NavigationLink(value: ProjectDetailDestination.advanced) {
                        ProjectDetailRow(icon: "ellipsis.circle.fill", tint: .secondary, title: "Advanced") {
                            EmptyView()
                        }
                    }
                }
            }
            .formStyle(.grouped)
        } else if store.isLoadingDetail(for: projectName) {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = store.detailError(for: projectName) {
            ProjectDetailErrorView(
                error: error, onRetry: { Task { await store.fetchDetail(for: projectName) } })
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
/// which case the row simply drops out rather than resolving to a value. Add-ons lives on the
/// `.advanced` page instead, alongside Xdebug/Profiling/Config/Delete - only Services/Database/
/// URLs and Mailpit (added separately, below this section) stay on the glance page.
private struct ProjectDetailRowsSection: View {
    let projectName: String
    let project: DDEVProjectRecord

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
    let ddev: any ProjectConfigExecuting & DDEVConfigValueSourcing
    let store: ProjectDetailStore
    let addonStore: AddonStore
    @Binding var pendingDelete: DDEVProjectRecord.ID?
    let destination: ProjectDetailDestination

    var body: some View {
        if let project {
            switch destination {
            case .projectConfig:
                ProjectConfigView(
                    projectName: projectName, approot: project.approot, ddev: ddev, store: store,
                    shareProviderAvailability: store.shareProviderAvailability
                )
            case .service(let name):
                if let describeWave = project.describeWave,
                    let service = describeWave.services[name]
                {
                    ServiceDetailView(
                        projectName: projectName,
                        name: name,
                        service: service,
                        allServiceNames: Array(describeWave.services.keys)
                    )
                }
            case .servicesList:
                if let describeWave = project.describeWave {
                    ServicesListView(projectName: projectName, services: describeWave.services)
                }
            case .database:
                if let describeWave = project.describeWave, let db = describeWave.databaseInfo {
                    DatabaseDetailView(
                        db: db, projectName: projectName, approot: project.approot, store: store)
                }
            case .urls:
                if let describeWave = project.describeWave {
                    ProjectURLsDetailView(
                        projectName: projectName, urls: describeWave.urls, approot: project.approot, ddev: ddev,
                        store: store)
                }
            case .advanced:
                AdvancedSettingsView(
                    projectName: projectName, project: project, store: store, addonStore: addonStore,
                    pendingDelete: $pendingDelete)
            }
        }
    }
}

/// Everything the glance page defers behind one click: less-frequently-touched toggles/settings,
/// grouped by theme, plus the destructive Delete action at the bottom - moved off the glance page
/// per the project-detail-redesign-v2 decision (Variant B). Mailpit stays on the glance page
/// instead of here, since it's checked constantly during day-to-day development.
private struct AdvancedSettingsView: View {
    let projectName: String
    let project: DDEVProjectRecord
    let store: ProjectDetailStore
    let addonStore: AddonStore
    @Binding var pendingDelete: DDEVProjectRecord.ID?

    var body: some View {
        Form {
            Section("Debugging & Profiling") {
                XdebugToggleRow(projectName: projectName, project: project, store: store)
                ProfilingToggleRow(projectName: projectName, project: project, store: store)
            }
            Section("Management") {
                ProjectConfigRow(isLocked: store.operationLock.isLocked(projectName))
                AddonsRow(projectName: projectName, addonStore: addonStore)
            }
            Section {
                LabeledActionRow(
                    title: "Delete Project",
                    description:
                        "Removes its containers and configuration. A database snapshot is created first.",
                    buttonLabel: "Delete",
                    role: .destructive,
                    isPending: false,
                    action: { pendingDelete = projectName }
                )
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Advanced")
        .navigationSubtitle(projectName)
    }
}
