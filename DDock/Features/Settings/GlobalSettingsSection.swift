import SwiftUI

struct GlobalSettingsSection: View {
    let ddev: DDEVExecuting
    let shareProviderAvailability: ShareProviderAvailability
    var highlightedID: String?

    @State private var state: GlobalConfigState
    @FocusState private var focusedField: GlobalConfigState.TextField?

    init(ddev: DDEVExecuting, shareProviderAvailability: ShareProviderAvailability, highlightedID: String? = nil) {
        self.ddev = ddev
        self.shareProviderAvailability = shareProviderAvailability
        self.highlightedID = highlightedID
        _state = State(initialValue: GlobalConfigState(ddev: ddev))
    }

    var body: some View {
        Group {
            // Section headers and field labels are static - known at compile time, not fetched -
            // so they render immediately. Only the value side of each row waits on `state.load()`.
            Section("Performance") {
                LabeledContent("Performance Mode") {
                    loadableValue {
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
                }
                .id("global.performanceMode")
                .listRowBackground(searchHighlightBackground("global.performanceMode", highlightedID: highlightedID))
            }

            Section("Router") {
                LabeledContent("Router HTTP Port") {
                    loadableValue {
                        TextField("", text: $state.routerHTTPPort)
                            .labelsHidden()
                            .frame(width: 80)
                            .focused($focusedField, equals: .routerHTTPPort)
                            .onSubmit { Task { await state.commit(.routerHTTPPort) } }
                    }
                }
                .id("global.routerHTTPPort")
                .listRowBackground(searchHighlightBackground("global.routerHTTPPort", highlightedID: highlightedID))

                LabeledContent("Router HTTPS Port") {
                    loadableValue {
                        TextField("", text: $state.routerHTTPSPort)
                            .labelsHidden()
                            .frame(width: 80)
                            .focused($focusedField, equals: .routerHTTPSPort)
                            .onSubmit { Task { await state.commit(.routerHTTPSPort) } }
                    }
                }
                .id("global.routerHTTPSPort")
                .listRowBackground(searchHighlightBackground("global.routerHTTPSPort", highlightedID: highlightedID))

                LabeledContent("Bind All Interfaces") {
                    loadableValue {
                        Toggle("", isOn: routerBindAllInterfacesBinding)
                            .labelsHidden()
                    }
                }
                .id("global.bindAllInterfaces")
                .listRowBackground(searchHighlightBackground("global.bindAllInterfaces", highlightedID: highlightedID))
            }

            Section("Mailpit") {
                LabeledContent("Mailpit HTTP Port") {
                    loadableValue {
                        TextField("", text: $state.mailpitHTTPPort)
                            .labelsHidden()
                            .frame(width: 80)
                            .focused($focusedField, equals: .mailpitHTTPPort)
                            .onSubmit { Task { await state.commit(.mailpitHTTPPort) } }
                    }
                }
                .id("global.mailpitHTTPPort")
                .listRowBackground(searchHighlightBackground("global.mailpitHTTPPort", highlightedID: highlightedID))

                LabeledContent("Mailpit HTTPS Port") {
                    loadableValue {
                        TextField("", text: $state.mailpitHTTPSPort)
                            .labelsHidden()
                            .frame(width: 80)
                            .focused($focusedField, equals: .mailpitHTTPSPort)
                            .onSubmit { Task { await state.commit(.mailpitHTTPSPort) } }
                    }
                }
                .id("global.mailpitHTTPSPort")
                .listRowBackground(searchHighlightBackground("global.mailpitHTTPSPort", highlightedID: highlightedID))
            }

            Section("Sharing") {
                LabeledContent("Default Share Provider") {
                    loadableValue {
                        Picker("", selection: shareDefaultProviderBinding) {
                            ForEach(DDEVTerminalCommand.ShareProvider.allCases, id: \.self) { provider in
                                Text(provider.displayName).tag(provider.rawValue)
                                    .disabled(!shareProviderAvailability.isAvailable(provider))
                            }
                        }
                        .labelsHidden()
                    }
                }
                .id("global.shareDefaultProvider")
                .listRowBackground(searchHighlightBackground("global.shareDefaultProvider", highlightedID: highlightedID))

                ForEach(DDEVTerminalCommand.ShareProvider.allCases, id: \.self) { provider in
                    shareProviderInstallRow(provider)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(selectedShareProvider.setupHint)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                    Link("Learn more about sharing", destination: DDEVTerminalCommand.ShareProvider.setupDocsURL)
                        .font(Theme.Typography.caption)
                }

                if let installError = shareProviderAvailability.installError {
                    Label(installError, systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.error)
                }
            }

            Section("Other") {
                LabeledContent("Instrumentation Opt-In") {
                    loadableValue {
                        Toggle("", isOn: instrumentationOptInBinding)
                            .labelsHidden()
                    }
                }
                .id("global.instrumentation")
                .listRowBackground(searchHighlightBackground("global.instrumentation", highlightedID: highlightedID))

                LabeledContent("Project TLD") {
                    loadableValue {
                        TextField("", text: $state.projectTLD)
                            .labelsHidden()
                            .frame(width: 120)
                            .focused($focusedField, equals: .projectTLD)
                            .onSubmit { Task { await state.commit(.projectTLD) } }
                    }
                }
                .id("global.projectTLD")
                .listRowBackground(searchHighlightBackground("global.projectTLD", highlightedID: highlightedID))

                LabeledContent("Use Hardened Images") {
                    loadableValue {
                        Toggle("", isOn: useHardenedImagesBinding)
                            .labelsHidden()
                    }
                }
                .id("global.hardenedImages")
                .listRowBackground(searchHighlightBackground("global.hardenedImages", highlightedID: highlightedID))
            }

            if let errorMessage = state.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.error)
            }
        }
        .task { await state.load() }
        .task { await shareProviderAvailability.refresh() }
        // Commits whichever text field just lost focus (the "blur" half of "apply on blur/Enter" -
        // `.onSubmit` above covers Enter, which doesn't itself change focus).
        .onChange(of: focusedField) { oldValue, _ in
            if let oldValue {
                Task { await state.commit(oldValue) }
            }
        }
    }

    @ViewBuilder
    private func loadableValue<Value: View>(@ViewBuilder _ value: () -> Value) -> some View {
        if state.isLoading {
            ProgressView()
                .controlSize(.small)
        } else {
            value()
        }
    }

    /// Resolves an empty stored value to ngrok, matching `shareDefaultProviderBinding`'s own
    /// display logic - used to pick which provider's setup hint to show.
    private var selectedShareProvider: DDEVTerminalCommand.ShareProvider {
        DDEVTerminalCommand.ShareProvider(rawValue: shareDefaultProviderBinding.wrappedValue) ?? .ngrok
    }

    /// One row per share provider showing its install state - shown regardless of which provider
    /// is currently selected above, since the picker's own `.disabled` tag means an uninstalled
    /// provider can never actually be selected to trigger this from there.
    @ViewBuilder
    private func shareProviderInstallRow(_ provider: DDEVTerminalCommand.ShareProvider) -> some View {
        HStack {
            Image(systemName: shareProviderAvailability.isAvailable(provider) ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(shareProviderAvailability.isAvailable(provider) ? Theme.Colors.success : .secondary)
            Text(provider.displayName)
                .foregroundStyle(.secondary)
            Spacer()
            if shareProviderAvailability.installingProvider == provider {
                ProgressView().controlSize(.small)
            } else if !shareProviderAvailability.isAvailable(provider) {
                Button("Install via Homebrew") {
                    Task { await shareProviderAvailability.install(provider) }
                }
                .disabled(shareProviderAvailability.installingProvider != nil)
            }
        }
        .font(Theme.Typography.caption)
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

    /// An empty stored value means "never explicitly set" - ddev itself falls back to ngrok in
    /// that case, so the picker displays ngrok as selected without writing it explicitly until the
    /// user actually picks something.
    private var shareDefaultProviderBinding: Binding<String> {
        Binding(
            get: { state.shareDefaultProvider.isEmpty ? DDEVTerminalCommand.ShareProvider.ngrok.rawValue : state.shareDefaultProvider },
            set: { newValue in
                state.shareDefaultProvider = newValue
                Task { await state.apply(flag: "share-default-provider", value: newValue) }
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
