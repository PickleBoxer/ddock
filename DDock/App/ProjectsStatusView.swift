import SwiftUI

/// Left-click content, hosted as a custom-view `NSMenuItem` in `AppDelegate.statusMenu`.
/// `model` is shared, owned by `AppDelegate` - see `AppDelegate.projectsModel`.
struct ProjectsStatusView: View {
    let model: ListModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("DDEV Projects")
                .font(.headline)
                .padding([.top, .horizontal])

            Group {
                if model.projects.isEmpty && model.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else if model.projects.isEmpty {
                    Text(model.error?.localizedDescription ?? "No DDEV projects found")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(model.projects) { project in
                                ProjectRow(project: project)
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                }
            }
            .padding(.horizontal)
            .padding(.bottom)
        }
        .frame(width: 280)
    }
}
