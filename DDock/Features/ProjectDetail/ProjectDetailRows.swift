import SwiftUI

/// `ProjectDetailView`'s pushed `NavigationStack` destinations - not private to that type since
/// `ServicesListView` (below) also pushes into `.service` from its own row.
enum ProjectDetailDestination: Hashable {
    case service(name: String)
    case servicesList
    case database
    case urls
    case projectConfig
    case advanced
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

/// A plain `Button`, not a `Toggle` - a `Toggle`'s native `NSSwitch` is expensive for AppKit to
/// redraw on this screen specifically, and this row shows on/off via its own label and tint
/// instead. `ddev xdebug` has an explicit on/off, so this drives the desired state directly via
/// `store.setXdebug` rather than a blind toggle-and-refetch. `isOn` mirrors `store.xdebugEnabled`
/// one-way, synced through `onChange` rather than a `Binding(get:set:)` built in the body.
/// `isSyncingFromStore` guards the sync write from re-triggering the same effect that calls
/// `store.setXdebug` - without it, every status refresh would re-issue the command. Disabled while
/// stopped, matching the `.task` on `ProjectDetailView` that skips the status check in the first
/// place.
struct XdebugToggleRow: View {
    let projectName: String
    let project: DDEVProjectRecord
    let store: any ProjectMaintaining
    @State private var isOn = false
    @State private var isSyncingFromStore = false

    var body: some View {
        let isRunning = project.isRunning
        let isBusy = store.isTogglingXdebug(currentlyEnabled: store.xdebugEnabled(for: projectName), for: projectName)
            || (isRunning && store.isLoadingXdebugStatus(for: projectName))
        HStack {
            TintedIcon(systemImage: "ladybug.fill", tint: isOn ? Theme.Colors.success : .secondary)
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
                Button(isOn ? "On" : "Off") { isOn.toggle() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!isRunning)
                    .help(isRunning ? "" : RunningRequirement.tooltip)
            }
        }
        .onChange(of: store.xdebugEnabled(for: projectName), initial: true) { _, newValue in
            isSyncingFromStore = true
            isOn = newValue
        }
        .onChange(of: isOn) { _, newValue in
            guard !isSyncingFromStore else {
                isSyncingFromStore = false
                return
            }
            Task { await store.setXdebug(enabled: newValue, for: projectName, approot: project.approot) }
        }
    }
}

/// DDEV has two independent profiling features sharing one row - see `ProfilingTarget`'s doc
/// comment for which one and why. `target` is the only thing here that reads `describeWave`, and
/// only as a single already-loaded field check, not a loading-state gate, so this row's `isBusy`
/// stays independent of the describe wave. A plain `Button`, not a `Toggle` - see
/// `XdebugToggleRow`'s doc comment for why. `isOn`/`isSyncingFromStore` mirror `target`'s live
/// status one-way, same as `XdebugToggleRow`. "Open" stays visible even when disabled/stopped,
/// rather than disappearing, so the feature stays discoverable.
struct ProfilingToggleRow: View {
    let projectName: String
    let project: DDEVProjectRecord
    let store: any ProjectMaintaining
    @State private var isOn = false
    @State private var isSyncingFromStore = false

    private var target: ProfilingTarget? { ProfilingTarget(xhprofMode: project.describeWave?.xhprofMode) }

    var body: some View {
        let isRunning = project.isRunning
        let isBusy = target.map { $0.isLoadingStatus(for: projectName, store: store) || $0.isToggling(for: projectName, store: store) } ?? true
        let tooltip = isRunning ? "" : RunningRequirement.tooltip
        HStack {
            TintedIcon(systemImage: "gauge.with.dots.needle.67percent", tint: isOn ? Theme.Colors.success : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(target?.title ?? "Profiling")
                Text(target?.description ?? "Records request performance for review.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let url = target?.openURL(for: project) {
                Button("Open") { WorkspaceLauncher.openInBrowser(urlString: url) }
                    .buttonStyle(.borderless)
                    .font(Theme.Typography.caption)
                    .disabled(!(isOn && isRunning))
                    .help(tooltip)
            }
            if target == nil || isBusy {
                ProgressView().controlSize(.small)
            } else {
                Button(isOn ? "On" : "Off") { isOn.toggle() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!isRunning)
                    .help(tooltip)
            }
        }
        .onChange(of: target?.isEnabled(for: projectName, store: store) ?? false, initial: true) { _, newValue in
            isSyncingFromStore = true
            isOn = newValue
        }
        .onChange(of: isOn) { _, newValue in
            guard !isSyncingFromStore else {
                isSyncingFromStore = false
                return
            }
            guard let target else { return }
            Task { await target.setEnabled(newValue, for: projectName, approot: project.approot, store: store) }
        }
    }
}

/// Pushed like Services/Database/URLs above, so a dirty Draft can be silently discarded by the
/// system back button/gesture - macOS gives no way to intercept a `NavigationStack` pop before it
/// happens. The explicit "Close" toolbar button on `ProjectConfigView` still gates on the dirty
/// draft; only the system-provided back affordance bypasses it. Disabled while a mutation is
/// already in flight for this project - the page's own writes go through the same `operationLock`.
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isRunning)
        .help(isRunning ? "" : RunningRequirement.tooltip)
    }
}

/// A pushed `NavigationStack` destination, not a standalone window. Status-forward: an aggregate
/// "X/Y running" section header, then rows led by a colored status dot rather than trailing status
/// text, per `project-detail-redesign-v2`'s decision (`.scratch/project-detail-redesign-v2`).
struct ServicesListView: View {
    let projectName: String
    let services: [String: DDEVServiceDetail]

    private var runningCount: Int { services.values.filter(\.isRunning).count }

    var body: some View {
        Form {
            Section("\(runningCount)/\(services.count) running") {
                ForEach(services.sorted(by: { $0.key < $1.key }), id: \.key) { name, service in
                    NavigationLink(value: ProjectDetailDestination.service(name: name)) {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(service.isRunning ? Theme.Colors.success : Color.secondary)
                                .frame(width: 8, height: 8)
                            Text(name)
                            Spacer()
                            Text(service.status.capitalized)
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Services")
        .navigationSubtitle(projectName)
    }
}
