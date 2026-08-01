import SwiftUI

/// A separate window, not a tab inline in `ProjectDetailView` - logs are a scrollable text blob
/// people keep open as a persistent reference while working, unlike that view's compact
/// glance-format tabs (Runtime/Database/Services/URLs). One-shot fetch only, no live-tailing -
/// see `.scratch/ddev-lifecycle-actions/issues/05-logs-scope-and-ui.md`. Owns its model via
/// `@State`, unlike `ProjectDetailView` - nothing else needs to reach into this window's state.
struct ProjectLogsView: View {
    @State private var model: ProjectLogsModel

    init(projectName: String, services: [String], selectedService: String, ddevService: DDEVService) {
        _model = State(initialValue: ProjectLogsModel(
            projectName: projectName, services: services, selectedService: selectedService, ddevService: ddevService
        ))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.projectName)
                .font(.title3)
                .fontWeight(.semibold)
                .padding()

            content
        }
        .navigationTitle("\(model.projectName) — Logs")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Service", selection: $model.selectedService) {
                    ForEach(model.services, id: \.self) { service in
                        Text(service).tag(service)
                    }
                }
                .labelsHidden()
                .frame(minWidth: 120)

                Button {
                    Task { await model.fetchLogs() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(model.isLoading)
                .help("Refresh")
            }
        }
        .containerBackground(Theme.Materials.window, for: .window)
        // Fires on first appearance and again whenever the picker changes service - a fresh
        // fetch either way, no separate .onAppear needed.
        .task(id: model.selectedService) {
            await model.fetchLogs()
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.logText.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.error {
            VStack(spacing: 8) {
                Text("Couldn't Load Logs")
                    .font(.headline)
                    .foregroundStyle(Theme.Colors.error)
                Text(error.localizedDescription)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Retry") {
                    Task { await model.fetchLogs() }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.logText.isEmpty {
            // Reachable, not just theoretical: `ddev logs` against a stopped project succeeds
            // (exit 0) with empty output rather than erroring - confirmed in
            // issues/02-error-model.md's Answer.
            ContentUnavailableView(
                "No Log Output",
                systemImage: "doc.text",
                description: Text("\(model.selectedService) has no recent log output.")
            )
        } else {
            ScrollView {
                Text(model.logText)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
        }
    }
}
