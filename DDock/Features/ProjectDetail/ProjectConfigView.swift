import SwiftUI

enum ProjectConfigCategory: String, CaseIterable, Identifiable, Hashable {
    case general = "General"
    case runtime = "Runtime"
    case xdebugPerformance = "Xdebug & Performance"
    case hostnames = "Hostnames"
    case composerCorepack = "Composer & Corepack"
    case environmentUploads = "Environment & Uploads"
    case sharing = "Sharing"

    var id: String { rawValue }
}

/// A pushed `NavigationStack` destination, like Services/Database/URLs - macOS gives no way to
/// intercept the system back button/gesture before it pops, so a dirty Draft can be silently
/// discarded that way (see `ProjectDetailRows.ProjectConfigRow`'s doc comment). The explicit
/// "Back" footer button below still gates on `state.isDirty` - only the system-provided back
/// affordance bypasses it. Both reads (describe-sourced, file-sourced) are forced fresh on every
/// appearance via `state.load()`, so edits always start from the project's current state.
///
/// Laid out as a `NavigationSplitView` sidebar of categories over a detail `Form` and footer,
/// matching `DatabaseDetailView`'s own structure (System Settings' sidebar-to-detail pattern)
/// rather than one long scrolling page - the same sections that used to be stacked vertically are
/// now one sidebar selection away instead. Row content is composed from `ProjectConfigSections.swift`;
/// this file only owns orchestration (state, navigation, dialogs).
struct ProjectConfigView: View {
    let projectName: String
    let store: any ProjectDetailCaching & ProjectLifecycleControlling
    let shareProviderAvailability: ShareProviderAvailability

    @State private var state: ProjectConfigState
    @State private var category: ProjectConfigCategory? = .general
    @State private var pendingClose = false
    /// Set when a folder picked for a path-valued field (docroot/Composer root/upload dirs) falls
    /// outside the project root - the picker rejects the selection rather than storing it
    /// (ADR-0014's "Project-root boundary"), and this surfaces why.
    @State private var pickerError: String?
    @Environment(\.dismiss) private var dismiss

    init(
        projectName: String, approot: String, ddev: any ProjectConfigExecuting & DDEVConfigValueSourcing,
        store: any ProjectDetailCaching & ProjectLifecycleControlling, shareProviderAvailability: ShareProviderAvailability
    ) {
        self.projectName = projectName
        self.store = store
        self.shareProviderAvailability = shareProviderAvailability
        _state = State(initialValue: ProjectConfigState(
            id: projectName, approot: approot, ddev: ddev, operationLock: store.operationLock, detailStore: store
        ))
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $category) {
                ForEach(ProjectConfigCategory.allCases) { cat in
                    Text(cat.rawValue)
                        .tag(cat)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 150, ideal: 170)
        } detail: {
            VStack(spacing: 0) {
                Form {
                    categoryContent
                    if let pickerError {
                        Label(pickerError, systemImage: "exclamationmark.triangle.fill")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Colors.error)
                    }
                }
                .formStyle(.grouped)

                Divider()
                ProjectConfigFooter(
                    isSaving: store.operationLock.currentOperation(for: projectName) == .setProjectConfig,
                    isSaveDisabled: !state.isDirty || !state.isValid || store.operationLock.isLocked(projectName),
                    onClose: requestClose,
                    onSave: { Task { await state.save() } }
                )
            }
            .navigationTitle((category ?? .general).rawValue)
            // Re-runs whenever the sidebar selection changes, including the very first
            // appearance - the closest practical signal to "the user is about to look at or
            // change this field" available without hooking into a Picker's own menu-open event.
            // Each loader below no-ops on every visit after its category's first.
            .task(id: category) {
                switch category ?? .general {
                case .general: state.loadProjectTypeOptionsIfNeeded()
                case .runtime: state.loadRuntimeOptionsIfNeeded()
                case .composerCorepack: state.loadComposerHintsIfNeeded()
                case .xdebugPerformance, .hostnames, .environmentUploads, .sharing: break
                }
            }
        }
        .navigationTitle("Project Config")
        .navigationSubtitle(projectName)
        .safeAreaInset(edge: .top) {
            if state.showRestartBanner && state.isRunning {
                ProjectConfigRestartBanner(
                    onRestart: {
                        state.showRestartBanner = false
                        Task { await store.restart(for: projectName) }
                    },
                    onDismiss: { state.showRestartBanner = false }
                )
            }
        }
        .task { await state.load() }
        .operationErrorAlert(store.operationLock, for: projectName)
        .confirmationDialog(
            "Unsaved Changes", isPresented: $pendingClose
        ) {
            Button("Save") { Task { await saveThenClose() } }
                .disabled(!state.isValid)
            Button("Discard", role: .destructive) {
                state.discardDraft()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You have unsaved changes to this project's configuration.")
        }
    }

    @ViewBuilder
    private var categoryContent: some View {
        switch category ?? .general {
        case .general:
            Section {
                ConfigPickerRow(
                    title: "Project Type", selection: $state.projectType,
                    options: state.projectTypeOptions, isLoading: state.isLoading
                )
                LabeledContent("Docroot") {
                    LoadableContent(isLoading: state.isLoading) {
                        FolderPickerRow(approot: state.approot, path: $state.docroot, pickerError: $pickerError)
                    }
                }
            }
        case .runtime:
            Section {
                ConfigPickerRow(
                    title: "PHP Version", selection: $state.phpVersion,
                    options: state.phpVersionOptions, isLoading: state.isLoading
                )
                LabeledContent("Node.js Version") {
                    LoadableContent(isLoading: state.isLoading) {
                        HintedComboBoxField(text: $state.nodejsVersion, hints: state.nodejsVersionHints)
                    }
                }
                ConfigPickerRow(
                    title: "Webserver Type", selection: $state.webserverType,
                    options: ["nginx-fpm", "apache-fpm", "generic"], isLoading: state.isLoading
                )
                ConfigPickerRow(
                    title: "Database Engine", selection: databaseEngineBinding,
                    options: state.databaseEngines, isLoading: state.isLoading, label: DDEVConfigField.engineDisplayName
                )
                ConfigPickerRow(
                    title: "Database Version", selection: databaseVersionBinding,
                    options: state.databaseVersions(for: state.currentDatabaseEngine), isLoading: state.isLoading
                )
            }
        case .xdebugPerformance:
            Section {
                ToggleRow(title: "Xdebug Enabled", isOn: $state.xdebugEnabled, isLoading: state.isLoading)
                ConfigPickerRow(
                    title: "Performance Mode", selection: $state.performanceMode,
                    options: ["global", "none", "mutagen"], isLoading: state.isLoading, label: Self.performanceModeLabel
                )
                ConfigPickerRow(
                    title: "XHProf Mode", selection: $state.xhprofMode,
                    options: ["global", "prepend", "xhgui"], isLoading: state.isLoading, label: Self.xhprofModeLabel
                )
                ToggleRow(title: "Fail on Hook Failure", isOn: $state.failOnHookFail, isLoading: state.isLoading)
            }
        case .hostnames:
            Section {
                StackedFieldRow(title: "Additional Hostnames", isLoading: state.isLoading) {
                    MacListCardEditor(
                        placeholder: "e.g. myproject or *.myproject", entries: $state.additionalHostnames,
                        isValid: DDEVConfigValidation.isValidHostname, errorText: "Enter a valid hostname."
                    )
                }
                StackedFieldRow(title: "Additional FQDNs", isLoading: state.isLoading) {
                    MacListCardEditor(
                        placeholder: "e.g. myproject.example.com", entries: $state.additionalFQDNs,
                        isValid: DDEVConfigValidation.isValidFQDN, errorText: "Enter a valid fully-qualified domain name."
                    )
                }
                ToggleRow(title: "Use DNS When Possible", isOn: $state.useDNSWhenPossible, isLoading: state.isLoading)
            }
        case .composerCorepack:
            Section {
                LabeledContent("Composer Version") {
                    LoadableContent(isLoading: state.isLoading) {
                        HintedComboBoxField(text: $state.composerVersion, hints: state.composerVersionHints)
                    }
                }
                LabeledContent("Composer Root") {
                    LoadableContent(isLoading: state.isLoading) {
                        FolderPickerRow(approot: state.approot, path: $state.composerRoot, pickerError: $pickerError)
                    }
                }
                ToggleRow(title: "Corepack Enable", isOn: $state.corepackEnable, isLoading: state.isLoading)
            }
        case .environmentUploads:
            Section {
                StackedFieldRow(title: "Web Environment", isLoading: state.isLoading) {
                    EnvironmentListEditor(entries: $state.webEnvironment)
                }
                StackedFieldRow(title: "Upload Dirs", isLoading: state.isLoading) {
                    FolderPathListEditor(approot: state.approot, paths: $state.uploadDirs, pickerError: $pickerError)
                }
            }
        case .sharing:
            Section {
                ShareDefaultProviderRow(
                    shareDefaultProvider: $state.shareDefaultProvider,
                    shareProviderAvailability: shareProviderAvailability, isLoading: state.isLoading
                )
            }
        }
    }

    private func requestClose() {
        if state.isDirty {
            pendingClose = true
        } else {
            dismiss()
        }
    }

    private func saveThenClose() async {
        await state.save()
        if store.operationLock.error(for: projectName) == nil {
            dismiss()
        }
    }

    private var databaseEngineBinding: Binding<String> {
        Binding(get: { state.currentDatabaseEngine }, set: { state.setDatabaseEngine($0) })
    }

    private var databaseVersionBinding: Binding<String> {
        Binding(get: { state.currentDatabaseVersion }, set: { state.setDatabaseVersion($0) })
    }

    private static func performanceModeLabel(_ value: String) -> String {
        switch value {
        case "global": "Global Default"
        case "none": "None"
        default: "Mutagen"
        }
    }

    private static func xhprofModeLabel(_ value: String) -> String {
        switch value {
        case "global": "Global Default"
        case "prepend": "Prepend"
        default: "XHGui"
        }
    }
}
