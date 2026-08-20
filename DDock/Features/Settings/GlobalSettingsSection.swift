import SwiftUI

struct GlobalSettingsSection: View {
    /// Kept in sync by hand with this section's `.id(_:)` anchors below - see `SettingsSearchIndex.swift`.
    static let searchEntries: [SettingsSearchEntry] = [
        .init(id: "global.performanceMode", label: "Performance Mode", category: .global),
        .init(id: "global.routerHTTPPort", label: "Router HTTP Port", category: .global),
        .init(id: "global.routerHTTPSPort", label: "Router HTTPS Port", category: .global),
        .init(id: "global.bindAllInterfaces", label: "Router Bind All Interfaces", category: .global),
        .init(id: "global.mailpitHTTPPort", label: "Mailpit HTTP Port", category: .global),
        .init(id: "global.mailpitHTTPSPort", label: "Mailpit HTTPS Port", category: .global),
        .init(id: "global.instrumentation", label: "Instrumentation Opt-In", category: .global),
        .init(id: "global.projectTLD", label: "Project TLD", category: .global),
        .init(id: "global.hardenedImages", label: "Use Hardened Images", category: .global),
    ]

    let ddev: any GlobalConfigExecuting
    var highlightedID: String?

    @State private var state: GlobalConfigState
    @FocusState private var focusedField: GlobalConfigState.Field?

    init(
        ddev: any GlobalConfigExecuting, operationLock: ProjectOperationLock, projectListing: any ProjectListing,
        highlightedID: String? = nil
    ) {
        self.ddev = ddev
        self.highlightedID = highlightedID
        _state = State(initialValue: GlobalConfigState(ddev: ddev, operationLock: operationLock, projectListing: projectListing))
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

    // Toggles/picker commit immediately via a custom `Binding`, not `.onChange(of:)` - see
    // `GlobalConfigState`'s doc comment for why `.onChange` would also fire from `load()`.

    private var performanceModeBinding: Binding<String> {
        Binding(
            get: { state.performanceMode },
            set: { newValue in
                state.performanceMode = newValue
                Task { await state.apply(.performanceMode, value: newValue) }
            }
        )
    }

    private var routerBindAllInterfacesBinding: Binding<Bool> {
        Binding(
            get: { state.routerBindAllInterfaces },
            set: { newValue in
                state.routerBindAllInterfaces = newValue
                Task { await state.apply(.routerBindAllInterfaces, value: newValue ? "true" : "false") }
            }
        )
    }

    private var instrumentationOptInBinding: Binding<Bool> {
        Binding(
            get: { state.instrumentationOptIn },
            set: { newValue in
                state.instrumentationOptIn = newValue
                Task { await state.apply(.instrumentationOptIn, value: newValue ? "true" : "false") }
            }
        )
    }

    private var useHardenedImagesBinding: Binding<Bool> {
        Binding(
            get: { state.useHardenedImages },
            set: { newValue in
                state.useHardenedImages = newValue
                Task { await state.apply(.useHardenedImages, value: newValue ? "true" : "false") }
            }
        )
    }
}
