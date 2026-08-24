import SwiftUI

/// `ProjectDetailView`'s pushed `NavigationStack` destinations - not private to that type since
/// `ServicesListView` (below) also pushes into `.service` from its own row.
enum ProjectDetailDestination: Hashable {
    case service(name: String)
    case servicesList
    case database
    case urls
    case projectConfig
}

/// The subtitle sharpens with PHP/performance-mode once the describe wave has loaded; until then
/// it falls back to just the project type.
struct ProjectIdentityCard: View {
    let projectName: String
    let project: DDEVProjectRecord

    var body: some View {
        HStack(spacing: 12) {
            ProjectTypeBadge(type: project.type, size: .large)
            VStack(alignment: .leading, spacing: 4) {
                Text(projectName)
                    .font(.title2)
                    .bold()
                Text(configurationSummary ?? project.type.capitalized)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, Theme.Spacing.sm)
    }

    private var configurationSummary: String? {
        guard let describeWave = project.describeWave else { return nil }
        var parts = [project.type.capitalized]
        if let php = describeWave.phpVersion { parts.append("PHP \(php)") }
        if let node = project.nodejsVersion { parts.append("Node.js \(node)") }
        if let mode = describeWave.performanceMode { parts.append(mode.capitalized) }
        return parts.joined(separator: " · ")
    }
}

/// Adaptive quick-connect toolbar group, centered in the toolbar's `.principal` placement. As
/// the window narrows, core actions (Terminal/Editor/Finder/Browser, in that priority order)
/// drop into the overflow menu one at a time instead of the whole toolbar collapsing into `>>`
/// at once. SSH/Share always live in the overflow menu regardless of width. Breakpoints are
/// tuned by feel, not measured.
struct ProjectQuickConnectToolbarGroup: View {
    let project: DDEVProjectRecord
    let windowWidth: CGFloat
    let store: any ProjectMaintaining
    @Binding var openInError: LaunchError?

    private var allKinds: [OpenInActionSet.Kind] { OpenInActionSet.kinds(for: project) }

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
                let isDisabled = kind.requiresRunning && !project.isRunning
                Button {
                    Task { await OpenInActionSet.perform(kind, approot: project.approot, openInError: $openInError) }
                } label: {
                    Label(kind.shortTitle, systemImage: kind.systemImage)
                }
                .disabled(isDisabled)
                .help(isDisabled ? RunningRequirement.tooltip : kind.menuTitle)
            }
            if !overflowKinds.isEmpty {
                Menu {
                    OpenInActionSet.menuItems(
                        for: project, kinds: overflowKinds, shareProviderAvailability: store.shareProviderAvailability, openInError: $openInError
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
/// `ServicesListView`. `services` is `nil` until the describe wave loads - the row itself stays
/// structurally identical throughout (a `NavigationLink` wrapping this same shape); only the
/// trailing value swaps in for the spinner, rather than the row's own identity flipping.
struct ServicesSummaryRow: View {
    let services: [String: DDEVServiceDetail]?

    var body: some View {
        let runningCount = services?.values.filter(\.isRunning).count ?? 0
        ProjectDetailRow(
            icon: "square.stack.3d.up.fill",
            tint: services != nil && runningCount == services?.count ? Theme.Colors.success : .secondary,
            title: "Services"
        ) {
            if let services {
                Text("\(runningCount)/\(services.count) running")
                    .foregroundStyle(.secondary)
                    .font(Theme.Typography.caption)
            } else {
                ProgressView().controlSize(.small)
            }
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
    let project: DDEVProjectRecord
    let store: any ProjectMaintaining

    var body: some View {
        let isRunning = project.isRunning
        let isBusy = store.isTogglingXdebug(for: projectName)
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
                    set: { _ in Task { await store.toggleXdebug(for: projectName, approot: project.approot) } }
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
    let project: DDEVProjectRecord
    let store: any ProjectMaintaining

    var body: some View {
        let isEnabled = project.describeWave?.xhguiStatus == "enabled"
        let isRunning = project.isRunning
        // Until the describe wave loads, `isEnabled` defaults to `false` with no way to tell that
        // apart from a genuinely-off project - show the same spinner used for toggling so the row
        // never claims a known state it doesn't actually have yet.
        let isBusy = project.describeWave == nil || store.isTogglingXHGui(currentlyEnabled: isEnabled, for: projectName)
        HStack {
            TintedIcon(systemImage: "gauge.with.dots.needle.67percent", tint: isEnabled ? Theme.Colors.success : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("XHGui Profiling")
                Text("Records request performance for review in XHGui's web UI.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let url = project.xhguiHTTPSURL ?? project.xhguiURL {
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
                    set: { newValue in Task { await store.setXHGui(enabled: newValue, for: projectName, approot: project.approot) } }
                ))
                .labelsHidden()
                .disabled(!isRunning)
                .help(isRunning ? "" : RunningRequirement.tooltip)
            }
        }
    }
}

/// Opens the Project Config page (ticket 07) - pushed like Services/Database/URLs above, at the
/// cost that a dirty Draft can be silently discarded by the system back button/gesture: macOS
/// gives no way to intercept a `NavigationStack` pop before it happens, unlike a sheet (see
/// ADR-0013's original reasoning, which this deliberately trades away for navigation consistency
/// with the other detail pages). The explicit "Close" toolbar button on `ProjectConfigView` still
/// gates on the dirty draft - only the system-provided back affordance bypasses it. Disabled while
/// a mutation is already in flight for this project (ADR-0011); the page's own writes go through
/// the very same `operationLock`.
struct ProjectConfigRow: View {
    let isLocked: Bool

    var body: some View {
        NavigationLink(value: ProjectDetailDestination.projectConfig) {
            ProjectDetailRow(icon: "slider.horizontal.3", tint: .secondary, title: "Project Config") {
                EmptyView()
            }
        }
        .disabled(isLocked)
    }
}

/// A static action, not a data-dependent link - `ddev mailpit` opens the project's Mailpit page
/// itself, so this row needs nothing from the describe wave (or even the list wave's own
/// `mailpitURL`/`mailpitHTTPSURL`) to know where to go, and is always shown rather than
/// conditionally appearing once a URL is known.
struct MailpitLinkRow: View {
    let approot: String
    let isRunning: Bool
    let store: any ProjectLifecycleControlling

    var body: some View {
        Button {
            Task { await store.launchGUIClient("mailpit", at: approot) }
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
