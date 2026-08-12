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

    let store: ProjectStore
    let projectName: String
    let ddevService: DDEVService
    @Environment(\.openWindow) private var openWindow
    @State private var openInError: OpenInServiceError?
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
                }
        }
        .task(id: projectName) {
            await store.fetchDetail(for: projectName)
        }
        .refreshOnAppActivation { await store.fetchDetail(for: projectName) }
        .openInErrorAlert($openInError)
        .ddevServiceErrorAlert(store.operationTracker.error(for: projectName)) {
            store.operationTracker.clearError(for: projectName)
        }
    }

    /// Gated by `isRunning` - DDEV tolerates a redundant call, but there's no reason to offer one.
    @ViewBuilder
    private func lifecycleButtons(isRunning: Bool) -> some View {
        if store.operationTracker.isPending(projectName) {
            ProgressView()
                .controlSize(.small)
        } else if isRunning {
            Button {
                Task { await store.stop(for: projectName) }
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .help("Stop")

            Button {
                Task { await store.restart(for: projectName) }
            } label: {
                Label("Restart", systemImage: "arrow.clockwise")
            }
            .help("Restart")
        } else {
            Button {
                Task { await store.start(for: projectName) }
            } label: {
                Label("Start", systemImage: "play.fill")
            }
            .help("Start")
        }
    }

    @ViewBuilder
    private var content: some View {
        Group {
            if let knownSummary {
                Form {
                    Section {
                        identityCard(for: knownSummary, detail: store.detail(for: projectName))
                        quickActionsBar(for: knownSummary)
                            .padding(.top, 4)
                    }

                    if let detail = store.detail(for: projectName) {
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
                    } else {
                        Section {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Loading details…")
                                    .foregroundStyle(.secondary)
                            }
                        }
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
                    DatabaseDetailView(db: db, approot: detail.approot, ddevService: ddevService)
                }
            case .urls:
                ProjectURLsDetailView(urls: detail.urls)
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

    @ViewBuilder
    private func quickActionsBar(for summary: any DDEVProjectSummary) -> some View {
        HStack(spacing: 12) {
            if summary.isRunning, let url = summary.primaryURL, !url.isEmpty {
                quickActionButton(title: "Launch in Browser", systemImage: "safari") {
                    OpenInService.openInBrowser(urlString: url)
                }
            }
            quickActionButton(title: "Terminal", systemImage: "terminal") {
                $openInError.capturingError { () throws(OpenInServiceError) in try OpenInService.openInTerminal(path: summary.approot) }
            }
            quickActionButton(title: "Finder", systemImage: "folder") {
                OpenInService.openInFinder(path: summary.approot)
            }
            quickActionButton(title: "Editor", systemImage: "chevron.left.forwardslash.chevron.right") {
                $openInError.capturingError { () throws(OpenInServiceError) in try OpenInService.openInEditor(path: summary.approot) }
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
