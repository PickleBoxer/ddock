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
    let model: ProjectDetailModel
    @Environment(\.openWindow) private var openWindow
    @State private var openInError: OpenInServiceError?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(model.projectName)
                .toolbar {
                    if let detail = model.detail {
                        ToolbarItemGroup(placement: .primaryAction) {
                            lifecycleButtons(for: detail)
                        }
                        ToolbarItemGroup(placement: .primaryAction) {
                            if detail.isRunning, let url = detail.primaryURL, !url.isEmpty {
                                Button {
                                    OpenInService.openInBrowser(urlString: url)
                                } label: {
                                    Label("Launch in Browser", systemImage: "safari")
                                }
                                .help("Launch in Browser")
                            }

                            Button {
                                openInTerminal(path: detail.approot)
                            } label: {
                                Label("Open in Terminal", systemImage: "terminal")
                            }
                            .help("Open in Terminal")

                            Button {
                                OpenInService.openInFinder(path: detail.approot)
                            } label: {
                                Label("Open in Finder", systemImage: "folder")
                            }
                            .help("Open in Finder")

                            Button {
                                openInEditor(path: detail.approot)
                            } label: {
                                Label("Open in Editor", systemImage: "chevron.left.forwardslash.chevron.right")
                            }
                            .help("Open in Editor")
                        }
                    }
                }
        }
        .containerBackground(Theme.Materials.window, for: .window)
        .task(id: model.projectName) {
            await model.fetchDetail()
        }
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
                VStack(alignment: .leading, spacing: 0) {
                    header(for: detail)
                        .padding()

                    TabView {
                        Tab("Runtime", systemImage: "gearshape") {
                            Form {
                                LabeledContent("Type", value: detail.type.capitalized)
                                if let php = detail.phpVersion {
                                    LabeledContent("PHP", value: php)
                                }
                                if let node = detail.nodejsVersion {
                                    LabeledContent("Node.js", value: node)
                                }
                                if let mode = detail.performanceMode {
                                    LabeledContent("Performance Mode", value: mode.capitalized)
                                }
                            }
                        }

                        if let db = detail.databaseInfo {
                            Tab("Database", systemImage: "cylinder") {
                                Form {
                                    LabeledContent("Type", value: "\(db.databaseType) \(db.databaseVersion)")
                                    LabeledContent("Host", value: "\(db.host):\(db.port)")
                                    LabeledContent("Username", value: db.username)
                                    LabeledContent("Password", value: db.password)
                                    LabeledContent("Database", value: db.databaseName)
                                }
                                // Credentials are meant to be copied into a database client.
                                .textSelection(.enabled)
                            }
                        }

                        if !detail.services.isEmpty {
                            Tab("Services", systemImage: "square.stack.3d.up") {
                                Form {
                                    ForEach(detail.services.sorted(by: { $0.key < $1.key }), id: \.key) { name, service in
                                        let isRunning = service.status.lowercased() == "running"
                                        LabeledContent {
                                            HStack(spacing: 8) {
                                                Label(service.status.capitalized, systemImage: isRunning ? "checkmark.circle.fill" : "circle")
                                                    .foregroundStyle(isRunning ? Theme.Colors.success : Color.secondary)
                                                    .font(Theme.Typography.caption)
                                                Button {
                                                    openWindow(value: ProjectLogsRequest(
                                                        projectName: model.projectName,
                                                        services: Array(detail.services.keys).sorted(),
                                                        selectedService: name
                                                    ))
                                                    NSApp.activateAfterOpeningWindow()
                                                } label: {
                                                    Label("View Logs", systemImage: "doc.text.magnifyingglass")
                                                }
                                                .buttonStyle(.borderless)
                                                .labelStyle(.iconOnly)
                                                .help("View Logs")
                                            }
                                        } label: {
                                            Text(name)
                                        }
                                    }
                                }
                            }
                        }

                        if !detail.urls.isEmpty {
                            Tab("URLs", systemImage: "network") {
                                Form {
                                    ForEach(detail.urls, id: \.self) { url in
                                        if let linkURL = URL(string: url) {
                                            Link(destination: linkURL) {
                                                Label(url, systemImage: url.hasPrefix("https") ? "lock.fill" : "globe")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Type logo on the left, the project name beside it.
    @ViewBuilder
    private func header(for detail: DDEVProjectDetail) -> some View {
        HStack(spacing: 12) {
            ProjectTypeBadge(type: detail.type, size: .header)

            Text(model.projectName)
                .font(.title3)
                .fontWeight(.semibold)
        }
    }
}

/// Project type logo - falls back to the type name itself when no `logo-<type>` asset exists
/// (e.g. `logo-laravel`, `logo-php` in `Assets.xcassets`; add more the same way, no code changes
/// needed). Used by `ProjectDetailView`'s header and `ListView`'s Type column - lives here rather
/// than a `Shared/` folder since exactly two features use it (see
/// `docs/architecture.md#when-to-add-shared`). Bundled logos are wordmarks (wide, not square), so
/// the frame constrains height only and lets width follow the asset's own aspect ratio.
struct ProjectTypeBadge: View {
    enum Size {
        case compact
        case header

        fileprivate var logoHeight: CGFloat { self == .compact ? 18 : 28 }
        fileprivate var maxLogoWidth: CGFloat { self == .compact ? 60 : 100 }
        fileprivate var fallbackPadding: (h: CGFloat, v: CGFloat) { self == .compact ? (Theme.Spacing.xs, 2) : (Theme.Spacing.sm, 6) }
        fileprivate var fallbackCornerRadius: CGFloat { self == .compact ? Theme.Radius.sm : Theme.Radius.md }
    }

    let type: String
    var size: Size = .header

    var body: some View {
        if let logo = NSImage(named: "logo-\(type.lowercased())") {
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
