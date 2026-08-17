import SwiftUI

struct GlobalSettingsSection: View {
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
