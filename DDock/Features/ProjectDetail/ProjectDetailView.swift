import AppKit
import SwiftUI

/// Shows a curated subset of `DDEVProjectDetail` - the model already carries everything
/// `ddev describe` returns, so more sections can be added here later without touching
/// `DDEVService` or the model.
///
/// `model` is shared, injected state - see `AppDelegate.openProjectDetailModels` - not owned
/// here, so a list-triggered lifecycle action can refresh this same instance (two-way refresh
/// with `ListModel`; see `.scratch/ddev-lifecycle-actions/issues/03-start-stop-restart-ux.md`).
struct ProjectDetailView: View {
    /// Value-based navigation for the Services/Database/URLs drill-down rows below - see
    /// `docs/project-detail.md`. Kept private since only this file pushes/handles it.
    private enum DetailDestination: Hashable {
        case service(name: String)
        case servicesList
        case database
        case urls
    }

    let model: ProjectDetailModel
    @Environment(\.openWindow) private var openWindow
    @State private var openInError: OpenInServiceError?
    /// Drives only the Refresh button's spin - `model.isRefreshing` is true for *any* in-flight
    /// fetch, including background ones (window open, app activation, a Start/Stop/Restart's
    /// follow-up refresh), so using it directly would spin the icon for those too. This is set
    /// solely by the button's own tap, so the animation reflects "I clicked this," not "a fetch
    /// happens to be running." See `ListView.isManualRefreshing` for the same pattern.
    @State private var isManualRefreshing = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(model.projectName)
                .navigationSubtitle(model.detail?.status.displayName ?? "")
                .navigationDestination(for: DetailDestination.self) { destination in
                    destinationView(for: destination)
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task {
                                isManualRefreshing = true
                                await model.fetchDetail()
                                isManualRefreshing = false
                            }
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                                .symbolEffect(.rotate, options: .repeating, isActive: isManualRefreshing)
                        }
                        .disabled(model.isRefreshing)
                        .help("Refresh")
                    }
                    if let detail = model.detail {
                        ToolbarSpacer(.fixed, placement: .primaryAction)
                        ToolbarItemGroup(placement: .primaryAction) {
                            lifecycleButtons(for: detail)
                        }
                    }
                }
        }
        .task(id: model.projectName) {
            await model.fetchDetail()
        }
        .refreshOnAppActivation { await model.fetchDetail() }
        .alert(
            "Couldn't Complete Action",
            isPresented: Binding(get: { openInError != nil }, set: { if !$0 { openInError = nil } }),
            presenting: openInError
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.localizedDescription)
        }
        .alert(
            "Couldn't Complete Action",
            isPresented: Binding(
                get: { model.operationTracker.error(for: model.projectName) != nil },
                set: { isPresented in
                    if !isPresented { model.operationTracker.clearError(for: model.projectName) }
                }),
            presenting: model.operationTracker.error(for: model.projectName)
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.localizedDescription)
        }
    }

    /// Gated by `isRunning`, same reasoning as `ListView`'s row menu - DDEV handles a "redundant"
    /// call gracefully, but there's no reason to offer one.
    @ViewBuilder
    private func lifecycleButtons(for detail: DDEVProjectDetail) -> some View {
        if model.operationTracker.isPending(model.projectName) {
            ProgressView()
                .controlSize(.small)
        } else if detail.isRunning {
            Button {
                Task { await model.stop() }
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .help("Stop")

            Button {
                Task { await model.restart() }
            } label: {
                Label("Restart", systemImage: "arrow.clockwise")
            }
            .help("Restart")
        } else {
            Button {
                Task { await model.start() }
            } label: {
                Label("Start", systemImage: "play.fill")
            }
            .help("Start")
        }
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

    @ViewBuilder
    private var content: some View {
        Group {
            if model.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = model.error {
                VStack(spacing: 8) {
                    Text("Error Loading Details")
                        .font(.headline)
                        .foregroundStyle(Theme.Colors.error)
                    Text(error.localizedDescription)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        Task { await model.fetchDetail() }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let detail = model.detail {
                Form {
                    Section {
                        identityCard(for: detail)
                        quickActionsBar(for: detail)
                            .padding(.top, 4)
                    }

                    Section {
                        NavigationLink(value: DetailDestination.servicesList) {
                            servicesRow(services: detail.services)
                        }

                        if let db = detail.databaseInfo {
                            NavigationLink(value: DetailDestination.database) {
                                databaseRow(databaseType: db.databaseType)
                            }
                        }

                        if !detail.urls.isEmpty {
                            NavigationLink(value: DetailDestination.urls) {
                                urlsRow(count: detail.urls.count)
                            }
                        }
                    }
                }
                .formStyle(.grouped)
            }
        }
    }

    @ViewBuilder
    private func destinationView(for destination: DetailDestination) -> some View {
        if let detail = model.detail {
            switch destination {
            case .service(let name):
                if let service = detail.services[name] {
                    ServiceDetailView(
                        projectName: model.projectName,
                        name: name,
                        service: service,
                        allServiceNames: Array(detail.services.keys)
                    )
                }
            case .servicesList:
                servicesList(services: detail.services)
            case .database:
                if let db = detail.databaseInfo {
                    DatabaseDetailView(db: db, approot: detail.approot)
                }
            case .urls:
                ProjectURLsDetailView(urls: detail.urls)
            }
        }
    }

    /// Logo beside the project name and a compact Type/PHP/Node.js/Performance Mode summary line -
    /// status moved to the window's `.navigationSubtitle`, so it's not repeated here.
    private func identityCard(for detail: DDEVProjectDetail) -> some View {
        HStack(spacing: 12) {
            ProjectTypeBadge(type: detail.type, size: .large)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.projectName)
                    .font(.title2)
                    .bold()
                Text(configurationSummary(for: detail))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, Theme.Spacing.sm)
    }

    /// Launch in Browser/Open in Terminal/Finder/Editor as one-click buttons in the body - moved
    /// out of the toolbar so they're always visible without checking there. Plain icon + text, no
    /// per-action tint, so they read as one calm row rather than competing for attention.
    @ViewBuilder
    private func quickActionsBar(for detail: DDEVProjectDetail) -> some View {
        HStack(spacing: 12) {
            if detail.isRunning, let url = detail.primaryURL, !url.isEmpty {
                quickActionButton(title: "Launch in Browser", systemImage: "safari") {
                    OpenInService.openInBrowser(urlString: url)
                }
            }
            quickActionButton(title: "Terminal", systemImage: "terminal") {
                openInTerminal(path: detail.approot)
            }
            quickActionButton(title: "Finder", systemImage: "folder") {
                OpenInService.openInFinder(path: detail.approot)
            }
            quickActionButton(title: "Editor", systemImage: "chevron.left.forwardslash.chevron.right") {
                openInEditor(path: detail.approot)
            }
        }
    }

    private func quickActionButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.title3)
                Text(title)
                    .font(.caption2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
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
    }

    private func servicesRow(services: [String: DDEVServiceDetail]) -> some View {
        let runningCount = services.values.filter { $0.status.lowercased() == "running" }.count
        return HStack {
            RowIcon(systemImage: "square.stack.3d.up.fill", tint: runningCount == services.count ? Theme.Colors.success : .secondary)
            Text("Services")
            Spacer()
            Text("\(runningCount)/\(services.count) running")
                .foregroundStyle(.secondary)
                .font(Theme.Typography.caption)
        }
    }

    private func serviceRow(name: String, service: DDEVServiceDetail) -> some View {
        let isRunning = service.status.lowercased() == "running"
        return HStack {
            RowIcon(systemImage: "square.stack.3d.up.fill", tint: isRunning ? Theme.Colors.success : .secondary)
            Text(name)
            Spacer()
            Text(service.status.capitalized)
                .foregroundStyle(.secondary)
                .font(Theme.Typography.caption)
        }
    }

    private func databaseRow(databaseType: String) -> some View {
        HStack {
            RowIcon(systemImage: "cylinder.fill", tint: .orange)
            Text("Database")
            Spacer()
            Text(DatabaseClientLauncher.displayName(for: databaseType))
                .foregroundStyle(.secondary)
                .font(Theme.Typography.caption)
        }
    }

    private func urlsRow(count: Int) -> some View {
        HStack {
            RowIcon(systemImage: "network", tint: .blue)
            Text("URLs")
            Spacer()
            Text("\(count)")
                .foregroundStyle(.secondary)
                .font(Theme.Typography.caption)
        }
    }
}

/// Project type logo - falls back to the type name itself when no `logo-<type>` asset exists
/// (e.g. `logo-laravel`, `logo-php` in `Assets.xcassets`; add more the same way, no code changes
/// needed). Used by `ProjectDetailView`'s identity card and `ListView`'s Type column - lives here
/// rather than a `Shared/` folder since exactly two features use it (see
/// `docs/architecture.md#when-to-add-shared`). Bundled logos are wordmarks (wide, not square), so
/// the frame constrains height only and lets width follow the asset's own aspect ratio.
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

    /// Falls back to the brand's base logo for a version-suffixed type (`drupal10`, `drupal11`,
    /// ...) that has no logo of its own - DDEV appends the version directly with no separator, so
    /// stripping trailing digits recovers the shared brand name (`drupal`).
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
