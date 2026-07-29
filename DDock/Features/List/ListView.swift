import SwiftUI

/// `model` is shared, injected state - see `AppDelegate.projectsModel` - not owned here, so this
/// view and the menu bar's status preview both read/refresh the same data.
struct ListView: View {
    let model: ListModel
    let detailWindows: ProjectDetailWindowManager
    @State private var tableSelection: DDEVProject.ID?
    @State private var searchText = ""

    private var filteredProjects: [DDEVProject] {
        guard !searchText.isEmpty else { return model.projects }
        return model.projects.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
                || ($0.primaryURL?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            content
                .searchable(text: $searchText, placement: .toolbar, prompt: "Search Projects")
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.error {
            VStack(spacing: 8) {
                Text("Error Loading Projects")
                    .font(.headline)
                    .foregroundColor(.red)
                Text(error.localizedDescription)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                switch error {
                case .notInstalled:
                    Link("Install DDEV", destination: URL(string: "https://ddev.com/get-started/")!)
                case .invalidOutput:
                    Button("Retry") {
                        Task { await model.fetchProjects() }
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.projects.isEmpty {
            ContentUnavailableView(
                "No Projects",
                systemImage: "shippingbox",
                description: Text("DDEV projects will appear here once you have some set up.")
            )
        } else if filteredProjects.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else {
            Table(filteredProjects, selection: $tableSelection) {
                TableColumn("Status") { project in
                    Label(project.status.displayName, systemImage: project.status.symbolName)
                        .foregroundStyle(project.status.tint)
                        .font(.callout)
                        .labelStyle(.titleAndIcon)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .width(100)

                TableColumn("Name") { project in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(project.name)
                        Text(project.location)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }

                TableColumn("Domain") { project in
                    HStack(spacing: 4) {
                        if let url = project.primaryURL, !url.isEmpty {
                            if url.hasPrefix("https") {
                                Image(systemName: "lock.fill")
                                    .font(.caption2)
                                    .accessibilityLabel("Secure connection")
                            }
                            Text(url)
                        } else {
                            Text("–")
                        }
                    }
                    .foregroundStyle(.secondary)
                }

                TableColumn("Type") { project in
                    Text(project.type.uppercased())
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color(.controlBackgroundColor))
                        .cornerRadius(4)
                }
                .width(70)

                TableColumn("") { project in
                    Button {
                        detailWindows.show(project)
                    } label: {
                        Image(systemName: "info.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Show project details")
                }
                .width(28)
            }
        }
    }
}

/// Display mapping kept local to `ListView` - `DDEVStatus` itself stays a plain, UI-agnostic
/// Foundation model (see `DDEVProject.swift`).
private extension DDEVStatus {
    var displayName: String {
        switch self {
        case .running: "Running"
        case .paused: "Paused"
        case .stopped: "Stopped"
        case .starting: "Starting"
        case .stopping: "Stopping"
        case .unknown: "Unknown"
        }
    }

    var symbolName: String {
        switch self {
        case .running: "checkmark.circle.fill"
        case .paused: "pause.circle.fill"
        case .stopped: "circle"
        case .starting, .stopping: "clock.fill"
        case .unknown: "questionmark.circle"
        }
    }

    var tint: Color {
        switch self {
        case .running: .green
        case .paused: .orange
        case .stopped: .secondary
        case .starting, .stopping: .blue
        case .unknown: .secondary
        }
    }
}

struct ProjectRow: View {
    let project: DDEVProject

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(project.isRunning ? Color.green : Color.secondary)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(project.name)
                    .font(.body)
                if let url = project.primaryURL, !url.isEmpty {
                    Text(url)
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    Text(project.location)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            Text(project.type.uppercased())
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundColor(.secondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(Color(.controlBackgroundColor))
                .cornerRadius(4)
        }
        .padding(.vertical, 2)
    }
}
