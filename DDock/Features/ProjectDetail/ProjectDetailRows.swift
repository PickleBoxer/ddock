import SwiftUI

/// `ProjectDetailView`'s pushed `NavigationStack` destinations - not private to that type since
/// `ServicesListView` (below) also pushes into `.service` from its own row.
enum ProjectDetailDestination: Hashable {
    case service(name: String)
    case servicesList
    case database
    case urls
}

/// `detail` sharpens the subtitle with PHP/Node/performance-mode once `describe` has loaded;
/// until then it falls back to just the project type from `summary`.
struct ProjectIdentityCard: View {
    let projectName: String
    let summary: any DDEVProjectSummary
    let detail: DDEVProjectDetail?

    var body: some View {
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

    private func configurationSummary(for detail: DDEVProjectDetail) -> String {
        var parts = [detail.type.capitalized]
        if let php = detail.phpVersion { parts.append("PHP \(php)") }
        if let node = detail.nodejsVersion { parts.append("Node.js \(node)") }
        if let mode = detail.performanceMode { parts.append(mode.capitalized) }
        return parts.joined(separator: " · ")
    }
}

/// Adaptive quick-connect toolbar group, centered in the toolbar's `.principal` placement. As
/// the window narrows, core actions (Terminal/Editor/Finder/Browser, in that priority order)
/// drop into the overflow menu one at a time instead of the whole toolbar collapsing into `>>`
/// at once. SSH/Share always live in the overflow menu regardless of width. Breakpoints are
/// tuned by feel, not measured.
struct ProjectQuickConnectToolbarGroup: View {
    let summary: any DDEVProjectSummary
    let windowWidth: CGFloat
    let store: any ProjectMaintaining
    @Binding var openInError: LaunchError?

    private var allKinds: [OpenInActionSet.Kind] { OpenInActionSet.kinds(for: summary) }

    private var coreKinds: [OpenInActionSet.Kind] {
        allKinds
            .filter { $0.toolbarPriority != nil }
            .sorted { $0.toolbarPriority! < $1.toolbarPriority! }
    }

    private var alwaysOverflowKinds: [OpenInActionSet.Kind] {
        allKinds.filter { $0.toolbarPriority == nil }
    }

    private var visibleCount: Int {
        let maxVisible: Int
        switch windowWidth {
        case 700...: maxVisible = 4
        case 600..<700: maxVisible = 3
        case 500..<600: maxVisible = 2
        case 400..<500: maxVisible = 1
        default: maxVisible = 0
        }
        return min(maxVisible, coreKinds.count)
    }

    private var visibleKinds: [OpenInActionSet.Kind] { Array(coreKinds.prefix(visibleCount)) }
    private var overflowKinds: [OpenInActionSet.Kind] { Array(coreKinds.dropFirst(visibleCount)) + alwaysOverflowKinds }

    var body: some View {
        HStack(spacing: 8) {
            ForEach(visibleKinds) { kind in
                let isDisabled = kind.requiresRunning && !summary.isRunning
                Button {
                    OpenInActionSet.perform(kind, approot: summary.approot, openInError: $openInError)
                } label: {
                    Label(kind.shortTitle, systemImage: kind.systemImage)
                }
                .disabled(isDisabled)
                .help(isDisabled ? RunningRequirement.tooltip : kind.menuTitle)
            }
            if !overflowKinds.isEmpty {
                Menu {
                    OpenInActionSet.menuItems(
                        for: summary, kinds: overflowKinds, shareProviderAvailability: store.shareProviderAvailability, openInError: $openInError
                    )
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .help("More")
            }
        }
    }
}

/// The icon-title-trailing shape shared by every detail summary row (services, database, URLs,
/// and their loading placeholders).
struct ProjectDetailRow<Trailing: View>: View {
    let icon: String
    let tint: Color
    let title: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack {
            TintedIcon(systemImage: icon, tint: tint)
            Text(title)
            Spacer()
            trailing()
        }
    }
}

/// The aggregate "Services" row shown on Project Detail's overview, before drilling into
/// `ServicesListView`.
struct ServicesSummaryRow: View {
    let services: [String: DDEVServiceDetail]

    var body: some View {
        let runningCount = services.values.filter(\.isRunning).count
        ProjectDetailRow(
            icon: "square.stack.3d.up.fill",
            tint: runningCount == services.count ? Theme.Colors.success : .secondary,
            title: "Services"
        ) {
            Text("\(runningCount)/\(services.count) running")
                .foregroundStyle(.secondary)
                .font(Theme.Typography.caption)
        }
    }
}

/// One service's row inside `ServicesListView`.
struct ServiceSummaryRow: View {
    let name: String
    let service: DDEVServiceDetail

    var body: some View {
        ProjectDetailRow(
            icon: "square.stack.3d.up.fill",
            tint: service.isRunning ? Theme.Colors.success : .secondary,
            title: name
        ) {
            Text(service.status.capitalized)
                .foregroundStyle(.secondary)
                .font(Theme.Typography.caption)
        }
    }
}

struct DatabaseSummaryRow: View {
    let databaseType: String

    var body: some View {
        ProjectDetailRow(icon: "cylinder.fill", tint: .orange, title: "Database") {
            Text(DatabaseClientLauncher.displayName(for: databaseType))
                .foregroundStyle(.secondary)
                .font(Theme.Typography.caption)
        }
    }
}

struct URLsSummaryRow: View {
    let count: Int

    var body: some View {
        ProjectDetailRow(icon: "network", tint: .blue, title: "URLs") {
            Text("\(count)")
                .foregroundStyle(.secondary)
                .font(Theme.Typography.caption)
        }
    }
}

/// `ddev xdebug toggle` always flips regardless of known state, so the toggle's `set` ignores
/// the new value it's handed and just fires the toggle - `store.xdebugEnabled` is the only
/// source of truth once the status check (or a refetch after toggling) resolves. Disabled
/// while stopped, matching the `.task` on `ProjectDetailView` that skips the status check in the
/// first place.
struct XdebugToggleRow: View {
    let projectName: String
    let detail: DDEVProjectDetail
    let store: any ProjectMaintaining

    var body: some View {
        let isRunning = detail.isRunning
        let isBusy = store.maintenanceOperationTracker.isPending(MaintenanceOperationID(projectID: projectName, kind: .toggleXdebug))
            || (isRunning && store.isLoadingXdebugStatus(for: projectName))
        HStack {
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
}

/// Also drives xhprof, which shares this same switch in the default configuration - see
/// `DDEV.setXHGui`. "Open" stays visible even when disabled/stopped, rather than disappearing,
/// so the feature stays discoverable.
struct XHGuiToggleRow: View {
    let projectName: String
    let detail: DDEVProjectDetail
    let store: any ProjectMaintaining

    var body: some View {
        let isEnabled = detail.xhguiStatus == "enabled"
        let isRunning = detail.isRunning
        let isBusy = store.maintenanceOperationTracker.isPending(MaintenanceOperationID(projectID: projectName, kind: .setXHGui(!isEnabled)))
        HStack {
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
}

/// This project's own `share_default_provider` override - a stateful 3-way picker (ngrok /
/// Cloudflared / Use Global Default), not a write-only action set, so the current override is
/// visible at a glance. Unlike Xdebug/XHGui, available whether or not the project is running -
/// `ddev config` doesn't require it.
struct ShareProviderRow: View {
    let projectName: String
    let approot: String
    let store: any ProjectMaintaining

    private static let useGlobalDefaultTag = "useGlobalDefault"

    private var selection: Binding<String> {
        Binding(
            get: { store.shareDefaultProvider(for: projectName) ?? Self.useGlobalDefaultTag },
            set: { newValue in
                let provider = DDEVTerminalCommand.ShareProvider(rawValue: newValue)
                Task { await store.setShareDefaultProvider(provider, for: projectName, approot: approot) }
            }
        )
    }

    var body: some View {
        let isBusy = DDEVTerminalCommand.ShareProvider.allCases.map { MaintenanceOperationID(projectID: projectName, kind: .setShareDefaultProvider($0)) }
            .contains { store.maintenanceOperationTracker.isPending($0) }
            || store.maintenanceOperationTracker.isPending(MaintenanceOperationID(projectID: projectName, kind: .setShareDefaultProvider(nil)))
        HStack {
            TintedIcon(systemImage: "personalhotspot", tint: .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Default Share Provider")
                Text("Which tunnel provider \"Share via Tunnel\" uses for this project.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isBusy || store.isLoadingShareDefaultProvider(for: projectName) {
                ProgressView().controlSize(.small)
            } else {
                Picker("", selection: selection) {
                    Text("Use Global Default").tag(Self.useGlobalDefaultTag)
                    ForEach(DDEVTerminalCommand.ShareProvider.allCases, id: \.self) { provider in
                        Text(provider.displayName).tag(provider.rawValue)
                            .disabled(!store.shareProviderAvailability.isAvailable(provider))
                    }
                }
                .labelsHidden()
            }
        }
        .task { await store.fetchShareDefaultProvider(for: projectName, approot: approot) }
    }
}

struct MailpitLinkRow: View {
    let url: String
    let isRunning: Bool

    var body: some View {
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

/// A pushed `NavigationStack` destination, not a standalone window.
struct ServicesListView: View {
    let projectName: String
    let services: [String: DDEVServiceDetail]

    var body: some View {
        Form {
            Section {
                ForEach(services.sorted(by: { $0.key < $1.key }), id: \.key) { name, service in
                    NavigationLink(value: ProjectDetailDestination.service(name: name)) {
                        ServiceSummaryRow(name: name, service: service)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Services")
        .navigationSubtitle(projectName)
    }
}
