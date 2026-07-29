import SwiftUI

/// Shows a curated subset of `DDEVProjectDetail` - the model already carries everything
/// `ddev describe` returns, so more sections can be added here later without touching
/// `DDEVService` or the model.
struct ProjectDetailView: View {
    @State private var model: ProjectDetailModel
    @Environment(\.dismiss) private var dismiss

    init(projectName: String) {
        _model = State(initialValue: ProjectDetailModel(projectName: projectName))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(model.projectName)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .frame(minWidth: 400, minHeight: 300)
        .task(id: model.projectName) {
            await model.fetchDetail()
        }
    }

    @ViewBuilder
    private var content: some View {
        Group {
            if model.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = model.error {
                VStack(spacing: 8) {
                    Text("Error Loading Details")
                        .font(.headline)
                        .foregroundStyle(.red)
                    Text(error.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        Task { await model.fetchDetail() }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let detail = model.detail {
                Form {
                    Section("Runtime") {
                        LabeledContent("Type", value: detail.type.capitalized)
                        if let php = detail.phpVersion {
                            LabeledContent("PHP", value: php)
                        }
                        if let node = detail.nodejsVersion {
                            LabeledContent("Node.js", value: node)
                        }
                        if let mode = detail.performanceMode {
                            LabeledContent("Performance Mode", value: mode.capitalized)
                        }
                    }

                    if let db = detail.databaseInfo {
                        Section("Database") {
                            LabeledContent("Type", value: "\(db.databaseType) \(db.databaseVersion)")
                            LabeledContent("Host", value: "\(db.host):\(db.port)")
                            LabeledContent("Username", value: db.username)
                            LabeledContent("Password", value: db.password)
                            LabeledContent("Database", value: db.databaseName)
                        }
                    }

                    Section("Services") {
                        ForEach(detail.services.sorted(by: { $0.key < $1.key }), id: \.key) { name, service in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(service.status == "running" ? Color.green : Color.secondary)
                                    .frame(width: 6, height: 6)
                                Text(name)
                                    .font(.callout)
                                Spacer()
                                Text(service.status)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if !detail.urls.isEmpty {
                        Section("URLs") {
                            ForEach(detail.urls, id: \.self) { url in
                                if let linkURL = URL(string: url) {
                                    Link(url, destination: linkURL)
                                        .font(.caption)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
