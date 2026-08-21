import SwiftUI

/// A standalone window rather than a tab in `ProjectDetailView`; one-shot fetch only, no live-tailing.
struct ProjectLogsView: View {
    @State private var model: ProjectLogsModel

    init(projectName: String, services: [String], selectedService: String, ddev: DDEV) {
        _model = State(initialValue: ProjectLogsModel(
            projectName: projectName, services: services, selectedService: selectedService, ddev: ddev
        ))
    }

    var body: some View {
        content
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
                    .disabled(model.isRefreshing)
                    .help("Refresh")
                }
            }
            .task(id: model.selectedService) {
                await model.fetchLogs()
            }
            .refreshOnAppActivation(ifKeyWindowTitle: "\(model.projectName) — Logs") { await model.fetchLogs() }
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
            // `ddev logs` against a stopped project exits 0 with empty output rather than erroring.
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
