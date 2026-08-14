import SwiftUI

/// A native `Settings` scene, not a `Window`. Sidebar `NavigationSplitView`, not a toolbar-tab
/// `TabView` - confirmed live against a 5-category prototype
/// (`.scratch/settings-redesign-v2/issues/04-sidebar-layout-decision.md`) that the sidebar holds up
/// at this category count, reversing an earlier 3-category toolbar-tab decision.
struct SettingsView: View {
    let toolchain: Toolchain
    let ddev: DDEVExecuting
    var onRunOnboarding: () -> Void

    @State private var category: SettingsCategory? = .general
    @State private var searchText = ""
    @State private var pendingScrollID: String?
    @State private var highlightedID: String?
    @State private var highlightResetTask: Task<Void, Never>?

    private var searchMatches: [SettingsSearchEntry] {
        guard !searchText.isEmpty else { return [] }
        return settingsSearchIndex.filter { $0.label.localizedStandardContains(searchText) }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            CategoryDetail(
                category: category ?? .general,
                toolchain: toolchain,
                ddev: ddev,
                onRunOnboarding: onRunOnboarding,
                pendingScrollID: $pendingScrollID,
                highlightedID: $highlightedID,
                highlightResetTask: $highlightResetTask
            )
        }
        .searchable(text: $searchText, prompt: "Search Settings")
        .searchSuggestions {
            ForEach(searchMatches) { entry in
                Button {
                    jump(to: entry)
                } label: {
                    Label(entry.label, systemImage: entry.category.symbolName)
                }
            }
        }
        .onSubmit(of: .search) {
            if let first = searchMatches.first { jump(to: first) }
        }
    }

    private var sidebar: some View {
        List(selection: $category) {
            ForEach(SettingsCategory.allCases) { category in
                Label {
                    Text(category.title)
                } icon: {
                    TintedIcon(systemImage: category.symbolName, tint: category.tint, size: 20)
                }
                .tag(category)
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 150, ideal: 170)
    }

    private func jump(to entry: SettingsSearchEntry) {
        searchText = ""
        pendingScrollID = entry.id
        category = entry.category
    }
}

// MARK: - Category

enum SettingsCategory: String, CaseIterable, Identifiable, Hashable {
    case general, apps, projects, global, maintenance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .apps: "Apps"
        case .projects: "Projects"
        case .global: "Global"
        case .maintenance: "Maintenance"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape.fill"
        case .apps: "app.badge.fill"
        case .projects: "folder.fill"
        case .global: "globe"
        case .maintenance: "wrench.and.screwdriver.fill"
        }
    }

    var tint: Color {
        switch self {
        case .general: .gray
        case .apps: .blue
        case .projects: .orange
        case .global: .teal
        case .maintenance: .red
        }
    }
}

// MARK: - Search index

struct SettingsSearchEntry: Identifiable {
    let id: String
    let label: String
    let category: SettingsCategory
}

/// Hand-authored: one entry per addressable control, kept in sync by hand - there's no reflection
/// shortcut for enumerating a `Form`'s rows and labels at runtime
/// (`.scratch/settings-redesign-v2/research/search-jump-to-control.md`). Every `id` here has a
/// matching `.id(_:)` anchor at its control's call site below.
let settingsSearchIndex: [SettingsSearchEntry] = [
    .init(id: "general.ddevStatus", label: "DDEV Status", category: .general),
    .init(id: "general.checkEnvironment", label: "Check Environment", category: .general),
    .init(id: "general.launchAtLogin", label: "Launch DDock at Login", category: .general),
    .init(id: "apps.defaultEditor", label: "Default Editor", category: .apps),
    .init(id: "apps.preferredTerminal", label: "Preferred Terminal", category: .apps),
    .init(id: "projects.addFolder", label: "Project Folders", category: .projects),
    .init(id: "global.performanceMode", label: "Performance Mode", category: .global),
    .init(id: "global.routerHTTPPort", label: "Router HTTP Port", category: .global),
    .init(id: "global.routerHTTPSPort", label: "Router HTTPS Port", category: .global),
    .init(id: "global.bindAllInterfaces", label: "Router Bind All Interfaces", category: .global),
    .init(id: "global.mailpitHTTPPort", label: "Mailpit HTTP Port", category: .global),
    .init(id: "global.mailpitHTTPSPort", label: "Mailpit HTTPS Port", category: .global),
    .init(id: "global.instrumentation", label: "Instrumentation Opt-In", category: .global),
    .init(id: "global.projectTLD", label: "Project TLD", category: .global),
    .init(id: "global.hardenedImages", label: "Use Hardened Images", category: .global),
    .init(id: "maintenance.poweroff", label: "Poweroff", category: .maintenance),
    .init(id: "maintenance.cleanAll", label: "Clean All", category: .maintenance),
    .init(id: "maintenance.deleteImages", label: "Delete All Images", category: .maintenance),
]

// MARK: - Detail

/// Owns the single `ScrollViewReader`/`Form` pair for whichever category is selected. `scrollTo` is
/// never called inline - only reactively, from `.onChange`/`.onAppear`, once the target row exists
/// in the tree (confirmed necessary live; see the research doc's documented `ScrollViewReader`
/// restriction).
private struct CategoryDetail: View {
    let category: SettingsCategory
    let toolchain: Toolchain
    let ddev: DDEVExecuting
    var onRunOnboarding: () -> Void
    @Binding var pendingScrollID: String?
    @Binding var highlightedID: String?
    @Binding var highlightResetTask: Task<Void, Never>?

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                categoryContent(proxy: proxy)
            }
            .formStyle(.grouped)
            .onChange(of: pendingScrollID) {
                scrollToPendingIfNeeded(proxy: proxy)
            }
        }
        .navigationTitle(category.title)
    }

    @ViewBuilder
    private func categoryContent(proxy: ScrollViewProxy) -> some View {
        switch category {
        case .general:
            GeneralSection(toolchain: toolchain, onRunOnboarding: onRunOnboarding, highlightedID: highlightedID)
                .onAppear { scrollToPendingIfNeeded(proxy: proxy) }
        case .apps:
            AppsSection(highlightedID: highlightedID)
                .onAppear { scrollToPendingIfNeeded(proxy: proxy) }
        case .projects:
            ProjectsSection(highlightedID: highlightedID)
                .onAppear { scrollToPendingIfNeeded(proxy: proxy) }
        case .global:
            GlobalSection(ddev: ddev, highlightedID: highlightedID)
                .onAppear { scrollToPendingIfNeeded(proxy: proxy) }
        case .maintenance:
            MaintenanceSection(ddev: ddev, highlightedID: highlightedID)
                .onAppear { scrollToPendingIfNeeded(proxy: proxy) }
        }
    }

    private func scrollToPendingIfNeeded(proxy: ScrollViewProxy) {
        guard let targetID = pendingScrollID,
              settingsSearchIndex.first(where: { $0.id == targetID })?.category == category else { return }
        pendingScrollID = nil

        withAnimation {
            proxy.scrollTo(targetID, anchor: .center)
        }

        highlightResetTask?.cancel()
        highlightedID = targetID
        highlightResetTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation { highlightedID = nil }
        }
    }
}

/// Shared by every section below to flash whichever row a search jump landed on.
private func searchHighlightBackground(_ id: String, highlightedID: String?) -> Color? {
    highlightedID == id ? Color.yellow.opacity(0.3) : nil
}

// MARK: - General

private struct GeneralSection: View {
    let toolchain: Toolchain
    var onRunOnboarding: () -> Void
    var highlightedID: String?

    @State private var ddevStatus: ToolStatus?
    @State private var isLaunchAtLoginEnabled = LaunchAtLoginService.isEnabled
    @State private var launchAtLoginError: String?

    var body: some View {
        Group {
            LabeledContent("DDEV") {
                if let ddevStatus {
                    Label(ddevStatus.caption, systemImage: ddevStatus.symbolName)
                        .foregroundStyle(ddevStatus.tint)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .id("general.ddevStatus")
            .listRowBackground(searchHighlightBackground("general.ddevStatus", highlightedID: highlightedID))

            Button("Check Environment…") { onRunOnboarding() }
                .id("general.checkEnvironment")
                .listRowBackground(searchHighlightBackground("general.checkEnvironment", highlightedID: highlightedID))

            Toggle("Launch DDock at login", isOn: launchAtLoginBinding)
                .id("general.launchAtLogin")
                .listRowBackground(searchHighlightBackground("general.launchAtLogin", highlightedID: highlightedID))
            if let launchAtLoginError {
                Label(launchAtLoginError, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.error)
            }
        }
        .task {
            ddevStatus = await toolchain.status(.ddev)
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { isLaunchAtLoginEnabled },
            set: { newValue in
                do {
                    try LaunchAtLoginService.setEnabled(newValue)
                    isLaunchAtLoginEnabled = newValue
                    launchAtLoginError = nil
                } catch {
                    launchAtLoginError = error.localizedDescription
                }
            }
        )
    }
}

#Preview("General") {
    Form {
        GeneralSection(toolchain: Container().toolchain, onRunOnboarding: {})
    }
    .formStyle(.grouped)
    .frame(width: 380)
}

// MARK: - Apps

private struct AppsSection: View {
    var highlightedID: String?

    @State private var preference = EditorTerminalState()

    private var installedEditors: [KnownApp] { EditorLauncher.installedEditors }
    private var installedTerminals: [KnownApp] { TerminalLauncher.installedTerminals }

    var body: some View {
        Group {
            // A stored editor that's since been uninstalled matches no tag, so nothing shows selected.
            LabeledContent("Default Editor") {
                HStack {
                    Picker("", selection: $preference.editorBundleID) {
                        ForEach(installedEditors) { editor in
                            Text(editor.name).tag(editor.bundleIdentifier as String?)
                        }
                    }
                    .labelsHidden()
                    .disabled(installedEditors.isEmpty)

                    Button("Add…") {
                        if let editor = EditorLauncher.chooseCustomEditor() {
                            preference.editorBundleID = editor.bundleIdentifier
                        }
                    }
                }
            }
            .id("apps.defaultEditor")
            .listRowBackground(searchHighlightBackground("apps.defaultEditor", highlightedID: highlightedID))

            if installedEditors.isEmpty {
                Text("No supported editors found")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Here nil is a real choice, not just unset: it detects the OS default terminal at launch.
            Picker("Preferred Terminal", selection: $preference.terminalBundleID) {
                Text("Automatic").tag(String?.none)
                ForEach(installedTerminals) { terminal in
                    Text(terminal.name).tag(terminal.bundleIdentifier as String?)
                }
            }
            .id("apps.preferredTerminal")
            .listRowBackground(searchHighlightBackground("apps.preferredTerminal", highlightedID: highlightedID))
        }
    }
}

#Preview("Apps") {
    Form {
        AppsSection()
    }
    .formStyle(.grouped)
    .frame(width: 380)
}

// MARK: - Projects

private struct ProjectsSection: View {
    var highlightedID: String?

    @State private var preference = ProjectFoldersState()

    var body: some View {
        Group {
            if preference.folders.isEmpty {
                Text("No project folders added yet")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(preference.folders, id: \.self) { folder in
                    LabeledContent {
                        Button {
                            preference.removeFolder(path: folder)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    } label: {
                        Text(folder)
                    }
                }
            }

            Button("Add Folder…") {
                preference.addFolder()
            }
            .id("projects.addFolder")
            .listRowBackground(searchHighlightBackground("projects.addFolder", highlightedID: highlightedID))

            ForEach(ProjectFoldersStore.availableSuggestions, id: \.self) { suggestion in
                Button("Add \(URL(filePath: suggestion).lastPathComponent)") {
                    preference.addFolder(path: suggestion)
                }
            }
        }
    }
}

#Preview("Projects") {
    Form {
        ProjectsSection()
    }
    .formStyle(.grouped)
    .frame(width: 380)
}

// MARK: - Global

private struct GlobalSection: View {
    let ddev: DDEVExecuting
    var highlightedID: String?

    @State private var state: GlobalConfigState
    @FocusState private var focusedField: GlobalConfigState.TextField?

    init(ddev: DDEVExecuting, highlightedID: String? = nil) {
        self.ddev = ddev
        self.highlightedID = highlightedID
        _state = State(initialValue: GlobalConfigState(ddev: ddev))
    }

    var body: some View {
        Group {
            if state.isLoading {
                ProgressView()
            } else {
                Section("Performance") {
                    LabeledContent("Performance Mode") {
                        HStack {
                            Picker("", selection: performanceModeBinding) {
                                Text("None").tag("none")
                                Text("Mutagen").tag("mutagen")
                            }
                            .labelsHidden()
                            Button("Reset to Default") {
                                Task { await state.resetPerformanceMode() }
                            }
                        }
                    }
                    .id("global.performanceMode")
                    .listRowBackground(searchHighlightBackground("global.performanceMode", highlightedID: highlightedID))
                }

                Section("Router") {
                    LabeledContent("Router HTTP Port") {
                        TextField("", text: $state.routerHTTPPort)
                            .labelsHidden()
                            .frame(width: 80)
                            .focused($focusedField, equals: .routerHTTPPort)
                            .onSubmit { Task { await state.commit(.routerHTTPPort) } }
                    }
                    .id("global.routerHTTPPort")
                    .listRowBackground(searchHighlightBackground("global.routerHTTPPort", highlightedID: highlightedID))

                    LabeledContent("Router HTTPS Port") {
                        TextField("", text: $state.routerHTTPSPort)
                            .labelsHidden()
                            .frame(width: 80)
                            .focused($focusedField, equals: .routerHTTPSPort)
                            .onSubmit { Task { await state.commit(.routerHTTPSPort) } }
                    }
                    .id("global.routerHTTPSPort")
                    .listRowBackground(searchHighlightBackground("global.routerHTTPSPort", highlightedID: highlightedID))

                    Toggle("Bind All Interfaces", isOn: routerBindAllInterfacesBinding)
                        .id("global.bindAllInterfaces")
                        .listRowBackground(searchHighlightBackground("global.bindAllInterfaces", highlightedID: highlightedID))
                }

                Section("Mailpit") {
                    LabeledContent("Mailpit HTTP Port") {
                        TextField("", text: $state.mailpitHTTPPort)
                            .labelsHidden()
                            .frame(width: 80)
                            .focused($focusedField, equals: .mailpitHTTPPort)
                            .onSubmit { Task { await state.commit(.mailpitHTTPPort) } }
                    }
                    .id("global.mailpitHTTPPort")
                    .listRowBackground(searchHighlightBackground("global.mailpitHTTPPort", highlightedID: highlightedID))

                    LabeledContent("Mailpit HTTPS Port") {
                        TextField("", text: $state.mailpitHTTPSPort)
                            .labelsHidden()
                            .frame(width: 80)
                            .focused($focusedField, equals: .mailpitHTTPSPort)
                            .onSubmit { Task { await state.commit(.mailpitHTTPSPort) } }
                    }
                    .id("global.mailpitHTTPSPort")
                    .listRowBackground(searchHighlightBackground("global.mailpitHTTPSPort", highlightedID: highlightedID))
                }

                Section("Other") {
                    Toggle("Instrumentation Opt-In", isOn: instrumentationOptInBinding)
                        .id("global.instrumentation")
                        .listRowBackground(searchHighlightBackground("global.instrumentation", highlightedID: highlightedID))

                    LabeledContent("Project TLD") {
                        TextField("", text: $state.projectTLD)
                            .labelsHidden()
                            .frame(width: 120)
                            .focused($focusedField, equals: .projectTLD)
                            .onSubmit { Task { await state.commit(.projectTLD) } }
                    }
                    .id("global.projectTLD")
                    .listRowBackground(searchHighlightBackground("global.projectTLD", highlightedID: highlightedID))

                    Toggle("Use Hardened Images", isOn: useHardenedImagesBinding)
                        .id("global.hardenedImages")
                        .listRowBackground(searchHighlightBackground("global.hardenedImages", highlightedID: highlightedID))
                }
            }

            if let errorMessage = state.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.error)
            }
        }
        .task { await state.load() }
        // Commits whichever text field just lost focus (the "blur" half of "apply on blur/Enter" -
        // `.onSubmit` above covers Enter, which doesn't itself change focus).
        .onChange(of: focusedField) { oldValue, _ in
            if let oldValue {
                Task { await state.commit(oldValue) }
            }
        }
    }

    // Toggles/picker commit immediately via a custom `Binding`, not `.onChange(of:)` - see
    // `GlobalConfigState`'s doc comment for why `.onChange` would also fire from `load()`.

    private var performanceModeBinding: Binding<String> {
        Binding(
            get: { state.performanceMode },
            set: { newValue in
                state.performanceMode = newValue
                Task { await state.apply(flag: "performance-mode", value: newValue) }
            }
        )
    }

    private var routerBindAllInterfacesBinding: Binding<Bool> {
        Binding(
            get: { state.routerBindAllInterfaces },
            set: { newValue in
                state.routerBindAllInterfaces = newValue
                Task { await state.apply(flag: "router-bind-all-interfaces", value: newValue ? "true" : "false") }
            }
        )
    }

    private var instrumentationOptInBinding: Binding<Bool> {
        Binding(
            get: { state.instrumentationOptIn },
            set: { newValue in
                state.instrumentationOptIn = newValue
                Task { await state.apply(flag: "instrumentation-opt-in", value: newValue ? "true" : "false") }
            }
        )
    }

    private var useHardenedImagesBinding: Binding<Bool> {
        Binding(
            get: { state.useHardenedImages },
            set: { newValue in
                state.useHardenedImages = newValue
                Task { await state.apply(flag: "use-hardened-images", value: newValue ? "true" : "false") }
            }
        )
    }
}

// MARK: - Maintenance

private enum MaintenanceAction: String, CaseIterable, Identifiable {
    case poweroff, cleanAll, deleteImages

    var id: String { rawValue }

    var title: String {
        switch self {
        case .poweroff: "Poweroff"
        case .cleanAll: "Clean All"
        case .deleteImages: "Delete All Images"
        }
    }

    var searchID: String {
        switch self {
        case .poweroff: "maintenance.poweroff"
        case .cleanAll: "maintenance.cleanAll"
        case .deleteImages: "maintenance.deleteImages"
        }
    }

    var symbolName: String {
        switch self {
        case .poweroff: "power"
        case .cleanAll: "trash"
        case .deleteImages: "externaldrive.badge.xmark"
        }
    }

    var message: String {
        switch self {
        case .poweroff: "This stops all running DDEV projects and their containers. Projects can be started again individually."
        case .cleanAll: "This removes all stopped DDEV containers and unused DDEV Docker images system-wide. This cannot be undone."
        case .deleteImages: "This deletes all DDEV-related Docker images. They'll be re-downloaded the next time a project starts. This cannot be undone."
        }
    }
}

private struct MaintenanceSection: View {
    let ddev: DDEVExecuting
    var highlightedID: String?

    @State private var pendingAction: MaintenanceAction?
    @State private var runningAction: MaintenanceAction?
    @State private var errorMessage: String?

    var body: some View {
        Section {
            ForEach(MaintenanceAction.allCases) { action in
                Button {
                    pendingAction = action
                } label: {
                    HStack {
                        Label(action.title, systemImage: action.symbolName)
                        if runningAction == action {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }
                .disabled(runningAction != nil)
                .id(action.searchID)
                .listRowBackground(searchHighlightBackground(action.searchID, highlightedID: highlightedID))
            }
        }
        .confirmationDialog(
            pendingAction?.title ?? "",
            isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }),
            titleVisibility: .visible,
            presenting: pendingAction
        ) { action in
            Button(action.title, role: .destructive) {
                pendingAction = nil
                Task { await perform(action) }
            }
            Button("Cancel", role: .cancel) { pendingAction = nil }
        } message: { action in
            Text(action.message)
        }

        if let errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.error)
        }
    }

    private func perform(_ action: MaintenanceAction) async {
        runningAction = action
        do {
            switch action {
            case .poweroff: try await ddev.poweroff()
            case .cleanAll: try await ddev.cleanAll()
            case .deleteImages: try await ddev.deleteAllImages()
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        runningAction = nil
    }
}
