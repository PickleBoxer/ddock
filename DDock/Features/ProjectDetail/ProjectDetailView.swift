import AppKit
import SwiftUI

/// `store` is shared, injected state, so a list-triggered lifecycle action can refresh this same
/// project's detail wherever it's shown.
struct ProjectDetailView: View {
    private enum DetailDestination: Hashable {
        case service(name: String)
        case servicesList
        case database
        case urls
    }

    let store: any ProjectListing & ProjectDetailCaching & ProjectLifecycleControlling & DatabaseManaging & ProjectMaintaining
    let projectName: String
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @State private var openInError: LaunchError?
    @State private var pendingDelete: DDEVProject.ID?
    /// Separate from `store.isRefreshingDetail(for:)`, which is also true for background fetches -
    /// this spins only for the button's own tap.
    @State private var isManualRefreshing = false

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
                .navigationDestination(for: DetailDestination.self) { destination in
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
                    ToolbarItem(placement: .destructiveAction) {
                        Button(role: .destructive) {
                            pendingDelete = projectName
                        } label: {
                            Label("Delete Project", systemImage: "trash")
                        }
                        .tint(Theme.Colors.error)
                        .help("Delete Project")
                    }
                }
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
                VStack(spacing: 0) {
                    Form {
                        Section {
                            identityCard(for: knownSummary, detail: store.detail(for: projectName))
                        }

                        Section {
                            detailRows(detail: store.detail(for: projectName))
                        }

                        if let detail = store.detail(for: projectName) {
                            Section {
                                xdebugRow(detail: detail)
                                xhguiRow(detail: detail)
                                if let mailpitURL = detail.mailpitHTTPSURL ?? detail.mailpitURL {
                                    mailpitRow(url: mailpitURL, isRunning: detail.isRunning)
                                }
                            }
                        }
                    }
                    .formStyle(.grouped)

                    Divider()
                    footer(for: knownSummary)
                }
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
    @ViewBuilder
    private func detailRows(detail: DDEVProjectDetail?) -> some View {
        if let detail {
            NavigationLink(value: DetailDestination.servicesList) {
                servicesRow(services: detail.services)
            }
        } else {
            loadingRow(icon: "square.stack.3d.up.fill", tint: .secondary, title: "Services")
        }

        if let detail {
            if let db = detail.databaseInfo {
                NavigationLink(value: DetailDestination.database) {
                    databaseRow(databaseType: db.databaseType)
                }
            }
        } else {
            loadingRow(icon: "cylinder.fill", tint: .orange, title: "Database")
        }

        if let detail {
            if !detail.urls.isEmpty {
                NavigationLink(value: DetailDestination.urls) {
                    urlsRow(count: detail.urls.count)
                }
            }
        } else {
            loadingRow(icon: "network", tint: .blue, title: "URLs")
        }
    }

    private func loadingRow(icon: String, tint: Color, title: String) -> some View {
        HStack {
            TintedIcon(systemImage: icon, tint: tint)
            Text(title)
            Spacer()
            ProgressView()
                .controlSize(.small)
        }
    }

    @ViewBuilder
    private func destinationView(for destination: DetailDestination) -> some View {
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
                servicesList(services: detail.services)
            case .database:
                if let db = detail.databaseInfo {
                    DatabaseDetailView(db: db, projectName: projectName, approot: detail.approot, store: store)
                }
            case .urls:
                ProjectURLsDetailView(projectName: projectName, urls: detail.urls)
            }
        }
    }

    /// `detail` sharpens the subtitle with PHP/Node/performance-mode once `describe` has loaded;
    /// until then it falls back to just the project type from `summary`.
    private func identityCard(for summary: any DDEVProjectSummary, detail: DDEVProjectDetail?) -> some View {
        HStack(spacing: 12) {
            ProjectTypeBadge(type: summary.type, size: .large)
            VStack(alignment: .leading, spacing: 4) {
                Text(projectName)
                    .font(.title2)
                    .bold()
                Text(detail.map(configurationSummary) ?? summary.type.capitalized)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, Theme.Spacing.sm)
    }

    /// Quick-connect actions live here, pinned below the form regardless of scroll position -
    /// mirroring `DatabaseDetailView`'s footer of launcher buttons.
    private func footer(for summary: any DDEVProjectSummary) -> some View {
        HStack(spacing: 12) {
            OpenInActionSet.labeledButtons(for: summary, openInError: $openInError)
            Spacer()
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.lg)
    }

    private func configurationSummary(for detail: DDEVProjectDetail) -> String {
        var parts = [detail.type.capitalized]
        if let php = detail.phpVersion { parts.append("PHP \(php)") }
        if let node = detail.nodejsVersion { parts.append("Node.js \(node)") }
        if let mode = detail.performanceMode { parts.append(mode.capitalized) }
        return parts.joined(separator: " · ")
    }

    private func servicesList(services: [String: DDEVServiceDetail]) -> some View {
        Form {
            Section {
                ForEach(services.sorted(by: { $0.key < $1.key }), id: \.key) { name, service in
                    NavigationLink(value: DetailDestination.service(name: name)) {
                        serviceRow(name: name, service: service)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Services")
        .navigationSubtitle(projectName)
    }

    private func servicesRow(services: [String: DDEVServiceDetail]) -> some View {
        let runningCount = services.values.filter(\.isRunning).count
        return HStack {
            TintedIcon(systemImage: "square.stack.3d.up.fill", tint: runningCount == services.count ? Theme.Colors.success : .secondary)
            Text("Services")
            Spacer()
            Text("\(runningCount)/\(services.count) running")
                .foregroundStyle(.secondary)
                .font(Theme.Typography.caption)
        }
    }

    private func serviceRow(name: String, service: DDEVServiceDetail) -> some View {
        let isRunning = service.isRunning
        return HStack {
            TintedIcon(systemImage: "square.stack.3d.up.fill", tint: isRunning ? Theme.Colors.success : .secondary)
            Text(name)
            Spacer()
            Text(service.status.capitalized)
                .foregroundStyle(.secondary)
                .font(Theme.Typography.caption)
        }
    }

    private func databaseRow(databaseType: String) -> some View {
        HStack {
            TintedIcon(systemImage: "cylinder.fill", tint: .orange)
            Text("Database")
            Spacer()
            Text(DatabaseClientLauncher.displayName(for: databaseType))
                .foregroundStyle(.secondary)
                .font(Theme.Typography.caption)
        }
    }

    private func urlsRow(count: Int) -> some View {
        HStack {
            TintedIcon(systemImage: "network", tint: .blue)
            Text("URLs")
            Spacer()
            Text("\(count)")
                .foregroundStyle(.secondary)
                .font(Theme.Typography.caption)
        }
    }

    /// `ddev xdebug toggle` always flips regardless of known state, so the toggle's `set` ignores
    /// the new value it's handed and just fires the toggle - `store.xdebugEnabled` is the only
    /// source of truth once the status check (or a refetch after toggling) resolves. Disabled
    /// while stopped, matching the `.task` above that skips the status check in the first place.
    private func xdebugRow(detail: DDEVProjectDetail) -> some View {
        let isRunning = detail.isRunning
        let isBusy = store.maintenanceOperationTracker.isPending(MaintenanceOperationID(projectID: projectName, kind: .toggleXdebug))
            || (isRunning && store.isLoadingXdebugStatus(for: projectName))
        return HStack {
            TintedIcon(systemImage: "ladybug.fill", tint: store.xdebugEnabled(for: projectName) ? Theme.Colors.success : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Xdebug")
                Text("Step debugging for PHP, connected to your IDE.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isBusy {
                ProgressView().controlSize(.small)
            } else {
                Toggle("Xdebug", isOn: Binding(
                    get: { store.xdebugEnabled(for: projectName) },
                    set: { _ in Task { await store.toggleXdebug(for: projectName, approot: detail.approot) } }
                ))
                .labelsHidden()
                .disabled(!isRunning)
                .help(isRunning ? "" : RunningRequirement.tooltip)
            }
        }
    }

    /// Also drives xhprof, which shares this same switch in the default configuration - see
    /// `DDEV.setXHGui`. "Open" stays visible even when disabled/stopped, rather than disappearing,
    /// so the feature stays discoverable.
    private func xhguiRow(detail: DDEVProjectDetail) -> some View {
        let isEnabled = detail.xhguiStatus == "enabled"
        let isRunning = detail.isRunning
        let isBusy = store.maintenanceOperationTracker.isPending(MaintenanceOperationID(projectID: projectName, kind: .setXHGui(!isEnabled)))
        return HStack {
            TintedIcon(systemImage: "gauge.with.dots.needle.67percent", tint: isEnabled ? Theme.Colors.success : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("XHGui Profiling")
                Text("Records request performance for review in XHGui's web UI.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let url = detail.xhguiHTTPSURL ?? detail.xhguiURL {
                Button("Open") { WorkspaceLauncher.openInBrowser(urlString: url) }
                    .buttonStyle(.borderless)
                    .font(Theme.Typography.caption)
                    .disabled(!(isEnabled && isRunning))
                    .help(isEnabled && isRunning ? "" : RunningRequirement.tooltip)
            }
            if isBusy {
                ProgressView().controlSize(.small)
            } else {
                Toggle("XHGui Profiling", isOn: Binding(
                    get: { isEnabled },
                    set: { newValue in Task { await store.setXHGui(enabled: newValue, for: projectName, approot: detail.approot) } }
                ))
                .labelsHidden()
                .disabled(!isRunning)
                .help(isRunning ? "" : RunningRequirement.tooltip)
            }
        }
    }

    private func mailpitRow(url: String, isRunning: Bool) -> some View {
        Button {
            WorkspaceLauncher.openInBrowser(urlString: url)
        } label: {
            HStack {
                TintedIcon(systemImage: "envelope.fill", tint: .pink)
                Text("Mailpit")
                Spacer()
                Image(systemName: "arrow.up.right")
                    .foregroundStyle(.secondary)
                    .font(Theme.Typography.caption)
            }
        }
        .buttonStyle(.plain)
        .disabled(!isRunning)
        .help(isRunning ? "" : RunningRequirement.tooltip)
    }
}

/// Project type logo, falling back to the type name when no `logo-<type>` asset exists. Bundled
/// logos are wordmarks, so the frame constrains height only and lets width follow the aspect ratio.
struct ProjectTypeBadge: View {
    enum Size {
        case compact
        case header
        case large

        fileprivate var logoHeight: CGFloat {
            switch self {
            case .compact: 18
            case .header: 28
            case .large: 64
            }
        }

        fileprivate var maxLogoWidth: CGFloat {
            switch self {
            case .compact: 60
            case .header: 100
            case .large: 160
            }
        }

        fileprivate var fallbackPadding: (h: CGFloat, v: CGFloat) {
            switch self {
            case .compact: (Theme.Spacing.xs, 2)
            case .header: (Theme.Spacing.sm, 6)
            case .large: (Theme.Spacing.md, 10)
            }
        }

        fileprivate var fallbackCornerRadius: CGFloat {
            switch self {
            case .compact: Theme.Radius.sm
            case .header: Theme.Radius.md
            case .large: Theme.Radius.lg
            }
        }
    }

    let type: String
    var size: Size = .header

    /// DDEV appends the version with no separator (`drupal10`), so stripping trailing digits
    /// recovers the shared brand logo.
    private var logo: NSImage? {
        let key = type.lowercased()
        if let logo = NSImage(named: "logo-\(key)") {
            return logo
        }
        let baseKey = String(key.reversed().drop(while: \.isNumber).reversed())
        guard baseKey != key else { return nil }
        return NSImage(named: "logo-\(baseKey)")
    }

    var body: some View {
        if let logo {
            Image(nsImage: logo)
                .resizable()
                .scaledToFit()
                .frame(height: size.logoHeight)
                .frame(maxWidth: size.maxLogoWidth)
        } else {
            Text(type.uppercased())
                .font(Theme.Typography.badge)
                .foregroundStyle(.secondary)
                .padding(.horizontal, size.fallbackPadding.h)
                .padding(.vertical, size.fallbackPadding.v)
                .background(Theme.Colors.cardBackground)
                .clipShape(.rect(cornerRadius: size.fallbackCornerRadius))
        }
    }
}
