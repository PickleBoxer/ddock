import SwiftUI

/// A pushed `NavigationStack` destination, not a standalone window. Shows the project's current
/// URLs (derived from the describe wave, read-only) in the same `List`-card chrome Project Config
/// uses for its own editable lists, plus the Additional Hostnames/FQDNs editors themselves - the
/// actual `ddev config` knobs that produce new URLs - reusing `MacListCardEditor` directly so a
/// hostname/FQDN can be added without leaving this page for Project Config. Mirrors
/// `DatabaseDetailView`/`ProjectConfigView`'s own "Back"/"Save" footer and dirty-draft gate, per
/// `project-detail-redesign-v2`'s decision (`.scratch/project-detail-redesign-v2`).
struct ProjectURLsDetailView: View {
    let projectName: String
    let urls: [String]
    let store: ProjectDetailStore
    @State private var state: URLsEditorState
    @State private var pendingClose = false
    @Environment(\.dismiss) private var dismiss

    init(
        projectName: String, urls: [String], approot: String, ddev: any ProjectConfigExecuting,
        store: ProjectDetailStore
    ) {
        self.projectName = projectName
        self.urls = urls
        self.store = store
        _state = State(initialValue: URLsEditorState(
            id: projectName, approot: approot, ddev: ddev, operationLock: store.operationLock, detailStore: store))
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Current URLs") {
                    if urls.isEmpty {
                        Text("No URLs yet - start the project to see them.")
                            .foregroundStyle(.secondary)
                    } else {
                        CurrentURLsCard(urls: urls)
                    }
                }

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
                } footer: {
                    Text("Adding a hostname or FQDN here updates this project's DDEV config - restart to serve it.")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            if state.showRestartBanner && state.isRunning {
                ProjectConfigRestartBanner(
                    onRestart: {
                        state.showRestartBanner = false
                        Task { await store.restart(for: projectName) }
                    },
                    onDismiss: { state.showRestartBanner = false }
                )
            }

            Divider()
            footer
        }
        .navigationTitle("URLs")
        .navigationSubtitle(projectName)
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
            Text("You have unsaved changes to this project's URLs.")
        }
    }

    private var footer: some View {
        HStack {
            Button("Back", systemImage: "chevron.left", action: requestClose)
                .buttonStyle(.bordered)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle)
            Spacer()
            if store.operationLock.currentOperation(for: projectName) == .setProjectConfig {
                ProgressView().controlSize(.small)
            }
            Button("Save") { Task { await state.save() } }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle)
                .disabled(!state.isDirty || !state.isValid || store.operationLock.isLocked(projectName))
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.lg)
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
}

/// The read-only counterpart to `MacListCard`'s editable table chrome (same row height/visible-row
/// cap/card background) - the current URLs are derived from DDEV's router, not directly editable,
/// so there's no +/- footer here.
private struct CurrentURLsCard: View {
    let urls: [String]
    private static var rowHeight: CGFloat { 24 }
    private static var maxVisibleRows: Int { 5 }

    var body: some View {
        List {
            ForEach(urls, id: \.self) { url in
                if let linkURL = URL(string: url) {
                    Link(destination: linkURL) {
                        Label(url, systemImage: url.hasPrefix("https") ? "lock.fill" : "globe")
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .frame(height: CGFloat(max(1, min(urls.count, Self.maxVisibleRows))) * Self.rowHeight + Theme.Spacing.sm)
        .background(Theme.Colors.cardBackground)
        .clipShape(.rect(cornerRadius: Theme.Radius.lg))
    }
}

#Preview {
    NavigationStack {
        ProjectURLsDetailView(
            projectName: "myproject",
            urls: [
                "https://myproject.ddev.site",
                "https://myproject.ddev.site:8443",
                "http://myproject.ddev.site:8080"
            ],
            approot: "/Users/preview/myproject",
            ddev: Container().ddev,
            store: ProjectStore(
                ddev: Container().ddev, shareProviderAvailability: Container().shareProviderAvailability,
                operationLock: Container().operationLock
            )
        )
    }
}
