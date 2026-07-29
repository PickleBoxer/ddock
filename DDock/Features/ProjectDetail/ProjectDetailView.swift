import SwiftUI

/// Shows a curated subset of `DDEVProjectDetail` - the model already carries everything
/// `ddev describe` returns, so more sections can be added here later without touching
/// `DDEVService` or the model.
struct ProjectDetailView: View {
    @State private var model: ProjectDetailModel

    init(projectName: String) {
        _model = State(initialValue: ProjectDetailModel(projectName: projectName))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(model.projectName)
        }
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
                VStack(alignment: .leading, spacing: 0) {
                    header(for: detail)
                        .padding()

                    TabView {
                        Tab("Runtime", systemImage: "gearshape") {
                            Form {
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
                        }

                        if let db = detail.databaseInfo {
                            Tab("Database", systemImage: "cylinder") {
                                Form {
                                    LabeledContent("Type", value: "\(db.databaseType) \(db.databaseVersion)")
                                    LabeledContent("Host", value: "\(db.host):\(db.port)")
                                    LabeledContent("Username", value: db.username)
                                    LabeledContent("Password", value: db.password)
                                    LabeledContent("Database", value: db.databaseName)
                                }
                                // Credentials are meant to be copied into a database client.
                                .textSelection(.enabled)
                            }
                        }

                        if !detail.services.isEmpty {
                            Tab("Services", systemImage: "square.stack.3d.up") {
                                Form {
                                    ForEach(detail.services.sorted(by: { $0.key < $1.key }), id: \.key) { name, service in
                                        let isRunning = service.status.lowercased() == "running"
                                        LabeledContent {
                                            Label(service.status.capitalized, systemImage: isRunning ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(isRunning ? Color.green : Color.secondary)
                                                .font(.caption)
                                        } label: {
                                            Text(name)
                                        }
                                    }
                                }
                            }
                        }

                        if !detail.urls.isEmpty {
                            Tab("URLs", systemImage: "network") {
                                Form {
                                    ForEach(detail.urls, id: \.self) { url in
                                        if let linkURL = URL(string: url) {
                                            Link(destination: linkURL) {
                                                Label(url, systemImage: url.hasPrefix("https") ? "lock.fill" : "globe")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Type logo on the left - falls back to the type name itself when no `logo-<type>` asset
    /// exists (e.g. `logo-laravel`, `logo-php` in `Assets.xcassets`; add more the same way, no
    /// code changes needed) - and the project name beside it. Bundled logos are wordmarks (wide,
    /// not square), so the frame constrains height only and lets width follow the asset's own
    /// aspect ratio, capped so a very wide mark can't crowd out the project name.
    @ViewBuilder
    private func header(for detail: DDEVProjectDetail) -> some View {
        HStack(spacing: 12) {
            if let logo = NSImage(named: "logo-\(detail.type.lowercased())") {
                Image(nsImage: logo)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 28)
                    .frame(maxWidth: 100)
            } else {
                Text(detail.type.uppercased())
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color(.controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            Text(model.projectName)
                .font(.title3)
                .fontWeight(.semibold)
        }
    }
}
