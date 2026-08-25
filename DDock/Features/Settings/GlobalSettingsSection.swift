import SwiftUI

/// `state` is injected, not owned - hoisted to `SettingsView` and shared with `ShareSettingsSection`
/// (ADR-0013) so a Draft started here is still visible, and gated on, after switching to Sharing
/// or closing the window.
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

    @Bindable var state: GlobalConfigState
    var highlightedID: String?

    var body: some View {
        Group {
            // Section headers and field labels are static - known at compile time, not fetched -
            // so they render immediately. Only the value side of each row waits on `state.load()`.
            Section("Performance") {
                LabeledContent("Performance Mode") {
                    LoadableContent(isLoading: state.isLoading) {
                        HStack {
                            Picker("", selection: $state.performanceMode) {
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
                    LoadableContent(isLoading: state.isLoading) {
                        ValidatedTextField(
                            text: $state.routerHTTPPort, isValid: state.isRouterHTTPPortValid && state.arePortsDistinct,
                            errorText: portErrorText(state.isRouterHTTPPortValid), width: 80
                        )
                    }
                }
                .id("global.routerHTTPPort")
                .listRowBackground(searchHighlightBackground("global.routerHTTPPort", highlightedID: highlightedID))

                LabeledContent("Router HTTPS Port") {
                    LoadableContent(isLoading: state.isLoading) {
                        ValidatedTextField(
                            text: $state.routerHTTPSPort, isValid: state.isRouterHTTPSPortValid && state.arePortsDistinct,
                            errorText: portErrorText(state.isRouterHTTPSPortValid), width: 80
                        )
                    }
                }
                .id("global.routerHTTPSPort")
                .listRowBackground(searchHighlightBackground("global.routerHTTPSPort", highlightedID: highlightedID))

                LabeledContent("Bind All Interfaces") {
                    LoadableContent(isLoading: state.isLoading) {
                        Toggle("", isOn: $state.routerBindAllInterfaces)
                            .labelsHidden()
                    }
                }
                .id("global.bindAllInterfaces")
                .listRowBackground(searchHighlightBackground("global.bindAllInterfaces", highlightedID: highlightedID))
            }

            Section("Mailpit") {
                LabeledContent("Mailpit HTTP Port") {
                    LoadableContent(isLoading: state.isLoading) {
                        ValidatedTextField(
                            text: $state.mailpitHTTPPort, isValid: state.isMailpitHTTPPortValid && state.arePortsDistinct,
                            errorText: portErrorText(state.isMailpitHTTPPortValid), width: 80
                        )
                    }
                }
                .id("global.mailpitHTTPPort")
                .listRowBackground(searchHighlightBackground("global.mailpitHTTPPort", highlightedID: highlightedID))

                LabeledContent("Mailpit HTTPS Port") {
                    LoadableContent(isLoading: state.isLoading) {
                        ValidatedTextField(
                            text: $state.mailpitHTTPSPort, isValid: state.isMailpitHTTPSPortValid && state.arePortsDistinct,
                            errorText: portErrorText(state.isMailpitHTTPSPortValid), width: 80
                        )
                    }
                }
                .id("global.mailpitHTTPSPort")
                .listRowBackground(searchHighlightBackground("global.mailpitHTTPSPort", highlightedID: highlightedID))
            }

            Section("Other") {
                LabeledContent("Instrumentation Opt-In") {
                    LoadableContent(isLoading: state.isLoading) {
                        Toggle("", isOn: $state.instrumentationOptIn)
                            .labelsHidden()
                    }
                }
                .id("global.instrumentation")
                .listRowBackground(searchHighlightBackground("global.instrumentation", highlightedID: highlightedID))

                LabeledContent("Project TLD") {
                    LoadableContent(isLoading: state.isLoading) {
                        ValidatedTextField(
                            text: $state.projectTLD, isValid: state.isProjectTLDValid,
                            errorText: "Enter a valid TLD, e.g. \"ddev.site\".", width: 120
                        )
                    }
                }
                .id("global.projectTLD")
                .listRowBackground(searchHighlightBackground("global.projectTLD", highlightedID: highlightedID))

                LabeledContent("Use Hardened Images") {
                    LoadableContent(isLoading: state.isLoading) {
                        Toggle("", isOn: $state.useHardenedImages)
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
    }

    private func portErrorText(_ isInRange: Bool) -> String {
        isInRange ? "Ports must be unique." : "Enter a port between 1 and 65535."
    }
}
