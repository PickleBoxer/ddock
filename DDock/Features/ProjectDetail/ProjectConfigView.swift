import SwiftUI

/// A pushed `NavigationStack` destination (ticket 07), not a standalone window - replaces the
/// former narrow `share_default_provider` picker with the curated `ddev config` flag surface
/// described in `.scratch/ddev-integration-refactor/issues/07-project-config-page.md`. Both reads
/// (describe-sourced, file-sourced) are forced fresh on every appearance via `state.load()`,
/// mirroring the "edit surfaces read fresh" principle applied everywhere else in this effort.
struct ProjectConfigView: View {
    let projectName: String
    let operationLock: ProjectOperationLock
    let shareProviderAvailability: ShareProviderAvailability

    @State private var state: ProjectConfigState
    @FocusState private var focusedField: ProjectConfigState.Field?

    private static let useGlobalDefaultTag = "useGlobalDefault"

    init(
        projectName: String, approot: String, ddev: any ProjectConfigExecuting,
        operationLock: ProjectOperationLock, detailStore: any ProjectDetailCaching,
        shareProviderAvailability: ShareProviderAvailability
    ) {
        self.projectName = projectName
        self.operationLock = operationLock
        self.shareProviderAvailability = shareProviderAvailability
        _state = State(initialValue: ProjectConfigState(
            id: projectName, approot: approot, ddev: ddev, operationLock: operationLock, detailStore: detailStore
        ))
    }

    var body: some View {
        Form {
            Section("Identity") {
                textRow("Project Type", text: $state.projectType, field: .projectType)
                textRow("Docroot", text: $state.docroot, field: .docroot)
            }

            Section("Runtime") {
                textRow("PHP Version", text: $state.phpVersion, field: .phpVersion)
                textRow("Node.js Version", text: $state.nodejsVersion, field: .nodejsVersion)
                webserverTypeRow
                textRow("Database", text: $state.database, field: .database, placeholder: "type:version")
            }

            Section("Xdebug & Performance") {
                toggleRow("Xdebug Enabled", isOn: xdebugEnabledBinding)
                performanceModeRow
                xhprofModeRow
                toggleRow("Fail on Hook Failure", isOn: failOnHookFailBinding)
            }

            Section("Hostnames") {
                textRow(
                    "Additional Hostnames", text: $state.additionalHostnames, field: .additionalHostnames,
                    placeholder: "comma-separated"
                )
                textRow(
                    "Additional FQDNs", text: $state.additionalFQDNs, field: .additionalFQDNs,
                    placeholder: "comma-separated"
                )
                toggleRow("Use DNS When Possible", isOn: useDNSWhenPossibleBinding)
            }

            Section("Composer & Corepack") {
                textRow("Composer Version", text: $state.composerVersion, field: .composerVersion)
                textRow("Composer Root", text: $state.composerRoot, field: .composerRoot)
                toggleRow("Corepack Enable", isOn: corepackEnableBinding)
            }

            Section("Environment & Uploads") {
                textRow(
                    "Web Environment", text: $state.webEnvironment, field: .webEnvironment,
                    placeholder: "KEY=value, comma-separated"
                )
                textRow("Upload Dirs", text: $state.uploadDirs, field: .uploadDirs, placeholder: "comma-separated")
            }

            Section("Sharing") {
                shareDefaultProviderRow
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Project Config")
        .navigationSubtitle(projectName)
        .task { await state.load() }
        .operationErrorAlert(operationLock, for: projectName)
        // Commits whichever text field just lost focus (the "blur" half of "apply on blur/Enter" -
        // `.onSubmit` on each row covers Enter, which doesn't itself change focus).
        .onChange(of: focusedField) { oldValue, _ in
            if let oldValue {
                Task { await state.commit(oldValue) }
            }
        }
    }

    @ViewBuilder
    private func loadableValue<Value: View>(@ViewBuilder _ value: () -> Value) -> some View {
        if state.isLoading {
            ProgressView().controlSize(.small)
        } else {
            value()
        }
    }

    private func textRow(_ title: String, text: Binding<String>, field: ProjectConfigState.Field, placeholder: String = "") -> some View {
        LabeledContent(title) {
            loadableValue {
                TextField(placeholder, text: text)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .focused($focusedField, equals: field)
                    .onSubmit { Task { await state.commit(field) } }
            }
        }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        LabeledContent(title) {
            loadableValue {
                Toggle("", isOn: isOn)
                    .labelsHidden()
            }
        }
    }

    private var webserverTypeRow: some View {
        LabeledContent("Webserver Type") {
            loadableValue {
                Picker("", selection: webserverTypeBinding) {
                    Text("nginx-fpm").tag("nginx-fpm")
                    Text("apache-fpm").tag("apache-fpm")
                    Text("generic").tag("generic")
                }
                .labelsHidden()
            }
        }
    }

    /// `describe -j` reports the *effective* (merged-with-global) value - see
    /// `ProjectConfigState.performanceMode`'s doc comment for the tradeoff this Picker accepts.
    private var performanceModeRow: some View {
        LabeledContent("Performance Mode") {
            loadableValue {
                Picker("", selection: performanceModeBinding) {
                    Text("Global Default").tag("global")
                    Text("None").tag("none")
                    Text("Mutagen").tag("mutagen")
                }
                .labelsHidden()
            }
        }
    }

    private var xhprofModeRow: some View {
        LabeledContent("XHProf Mode") {
            loadableValue {
                Picker("", selection: xhprofModeBinding) {
                    Text("Global Default").tag("global")
                    Text("Prepend").tag("prepend")
                    Text("XHGui").tag("xhgui")
                }
                .labelsHidden()
            }
        }
    }

    /// Mirrors the former `ShareProviderRow`'s exact 3-way shape (ngrok / Cloudflared / Use Global
    /// Default) - ticket 07's acceptance criterion that this behaves identically to the picker it
    /// replaces.
    private var shareDefaultProviderRow: some View {
        LabeledContent("Default Share Provider") {
            loadableValue {
                Picker("", selection: shareDefaultProviderBinding) {
                    Text("Use Global Default").tag(Self.useGlobalDefaultTag)
                    ForEach(DDEVTerminalCommand.ShareProvider.allCases, id: \.self) { provider in
                        Text(provider.displayName).tag(provider.rawValue)
                            .disabled(!shareProviderAvailability.isAvailable(provider))
                    }
                }
                .labelsHidden()
            }
        }
    }

    // Toggles/pickers commit immediately via a custom `Binding`, not `.onChange(of:)` - mirrors
    // `GlobalSettingsSection`'s existing rationale: `.onChange` would also fire when `load()`
    // populates these same properties on first appear.

    private var xdebugEnabledBinding: Binding<Bool> {
        Binding(
            get: { state.xdebugEnabled },
            set: { newValue in
                state.xdebugEnabled = newValue
                Task { await state.commit(.xdebugEnabled) }
            }
        )
    }

    private var failOnHookFailBinding: Binding<Bool> {
        Binding(
            get: { state.failOnHookFail },
            set: { newValue in
                state.failOnHookFail = newValue
                Task { await state.commit(.failOnHookFail) }
            }
        )
    }

    private var useDNSWhenPossibleBinding: Binding<Bool> {
        Binding(
            get: { state.useDNSWhenPossible },
            set: { newValue in
                state.useDNSWhenPossible = newValue
                Task { await state.commit(.useDNSWhenPossible) }
            }
        )
    }

    private var corepackEnableBinding: Binding<Bool> {
        Binding(
            get: { state.corepackEnable },
            set: { newValue in
                state.corepackEnable = newValue
                Task { await state.commit(.corepackEnable) }
            }
        )
    }

    private var webserverTypeBinding: Binding<String> {
        Binding(
            get: { state.webserverType },
            set: { newValue in
                state.webserverType = newValue
                Task { await state.commit(.webserverType) }
            }
        )
    }

    private var performanceModeBinding: Binding<String> {
        Binding(
            get: { state.performanceMode },
            set: { newValue in
                state.performanceMode = newValue
                Task { await state.commit(.performanceMode) }
            }
        )
    }

    private var xhprofModeBinding: Binding<String> {
        Binding(
            get: { state.xhprofMode },
            set: { newValue in
                state.xhprofMode = newValue
                Task { await state.commit(.xhprofMode) }
            }
        )
    }

    /// An empty stored value means never explicitly set - `ddev` falls back to the global default.
    private var shareDefaultProviderBinding: Binding<String> {
        Binding(
            get: { state.shareDefaultProvider.isEmpty ? Self.useGlobalDefaultTag : state.shareDefaultProvider },
            set: { newValue in
                let provider = DDEVTerminalCommand.ShareProvider(rawValue: newValue)
                state.shareDefaultProvider = provider?.rawValue ?? ""
                Task { await state.commit(.shareDefaultProvider) }
            }
        )
    }
}
