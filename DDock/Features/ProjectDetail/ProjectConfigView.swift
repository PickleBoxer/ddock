import SwiftUI

/// A sheet (ADR-0013), not a pushed `NavigationStack` destination - macOS gives no way to
/// intercept the system back button before it pops, so a Draft/Save surface that needs to gate
/// leaving on unsaved changes needs a presentation SwiftUI actually lets us control the dismissal
/// of. Replaces the former narrow `share_default_provider` picker with the curated `ddev config`
/// flag surface described in `.scratch/ddev-integration-refactor/issues/07-project-config-page.md`.
/// Both reads (describe-sourced, file-sourced) are forced fresh on every appearance via
/// `state.load()`, mirroring the "edit surfaces read fresh" principle applied everywhere else in
/// this effort.
struct ProjectConfigView: View {
    let projectName: String
    let store: any ProjectDetailCaching & ProjectLifecycleControlling
    let shareProviderAvailability: ShareProviderAvailability

    @State private var state: ProjectConfigState
    @State private var pendingClose = false
    @Environment(\.dismiss) private var dismiss

    private static let useGlobalDefaultTag = "useGlobalDefault"

    init(
        projectName: String, approot: String, ddev: any ProjectConfigExecuting,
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
        NavigationStack {
            Form {
                Section("Identity") {
                    textRow("Project Type", text: $state.projectType)
                    textRow("Docroot", text: $state.docroot)
                }

                Section("Runtime") {
                    textRow("PHP Version", text: $state.phpVersion)
                    textRow("Node.js Version", text: $state.nodejsVersion)
                    webserverTypeRow
                    textRow("Database", text: $state.database, placeholder: "type:version")
                }

                Section("Xdebug & Performance") {
                    toggleRow("Xdebug Enabled", isOn: $state.xdebugEnabled)
                    performanceModeRow
                    xhprofModeRow
                    toggleRow("Fail on Hook Failure", isOn: $state.failOnHookFail)
                }

                Section("Hostnames") {
                    textRow("Additional Hostnames", text: $state.additionalHostnames, placeholder: "comma-separated")
                    textRow("Additional FQDNs", text: $state.additionalFQDNs, placeholder: "comma-separated")
                    toggleRow("Use DNS When Possible", isOn: $state.useDNSWhenPossible)
                }

                Section("Composer & Corepack") {
                    textRow("Composer Version", text: $state.composerVersion)
                    textRow("Composer Root", text: $state.composerRoot)
                    toggleRow("Corepack Enable", isOn: $state.corepackEnable)
                }

                Section("Environment & Uploads") {
                    textRow("Web Environment", text: $state.webEnvironment, placeholder: "KEY=value, comma-separated")
                    textRow("Upload Dirs", text: $state.uploadDirs, placeholder: "comma-separated")
                }

                Section("Sharing") {
                    shareDefaultProviderRow
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Project Config")
            .navigationSubtitle(projectName)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: requestClose)
                }
                ToolbarItem(placement: .confirmationAction) {
                    HStack {
                        if store.operationLock.currentOperation(for: projectName) == .setProjectConfig {
                            ProgressView().controlSize(.small)
                        }
                        Button("Save") { Task { await state.save() } }
                            .disabled(!state.isDirty || store.operationLock.isLocked(projectName))
                    }
                }
            }
            .safeAreaInset(edge: .top) {
                if state.showRestartBanner && state.isRunning {
                    restartBanner
                }
            }
        }
        .interactiveDismissDisabled(state.isDirty)
        .task { await state.load() }
        .operationErrorAlert(store.operationLock, for: projectName)
        .confirmationDialog(
            "Unsaved Changes", isPresented: $pendingClose
        ) {
            Button("Save") { Task { await saveThenClose() } }
            Button("Discard", role: .destructive) {
                state.discardDraft()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You have unsaved changes to this project's configuration.")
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

    private var restartBanner: some View {
        HStack {
            Label("Restart this project for these changes to take effect.", systemImage: "arrow.triangle.2.circlepath")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.caution)
            Spacer()
            Button("Restart Project") {
                state.showRestartBanner = false
                Task { await store.restart(for: projectName) }
            }
            .controlSize(.small)
            Button("Dismiss", systemImage: "xmark") {
                state.showRestartBanner = false
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
        }
        .padding()
        .background(.bar)
    }

    @ViewBuilder
    private func loadableValue<Value: View>(@ViewBuilder _ value: () -> Value) -> some View {
        if state.isLoading {
            ProgressView().controlSize(.small)
        } else {
            value()
        }
    }

    private func textRow(_ title: String, text: Binding<String>, placeholder: String = "") -> some View {
        LabeledContent(title) {
            loadableValue {
                TextField(placeholder, text: text)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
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
                Picker("", selection: $state.webserverType) {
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
                Picker("", selection: $state.performanceMode) {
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
                Picker("", selection: $state.xhprofMode) {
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

    /// An empty stored value means never explicitly set - `ddev` falls back to the global default.
    private var shareDefaultProviderBinding: Binding<String> {
        Binding(
            get: { state.shareDefaultProvider.isEmpty ? Self.useGlobalDefaultTag : state.shareDefaultProvider },
            set: { newValue in
                let provider = DDEVTerminalCommand.ShareProvider(rawValue: newValue)
                state.shareDefaultProvider = provider?.rawValue ?? ""
            }
        )
    }
}
