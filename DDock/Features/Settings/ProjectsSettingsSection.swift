import SwiftUI

struct ProjectsSettingsSection: View {
    /// Kept in sync by hand with this section's `.id(_:)` anchors below - see `SettingsSearchIndex.swift`.
    static let searchEntries: [SettingsSearchEntry] = [
        .init(id: "projects.addFolder", label: "Project Folders", category: .projects),
    ]

    var highlightedID: String?

    @State private var preference = ProjectFoldersState()

    var body: some View {
        Group {
            if preference.folders.isEmpty {
                Text("No project folders added yet")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(preference.folders, id: \.self) { folder in
                    LabeledContent {
                        Button {
                            preference.removeFolder(path: folder)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    } label: {
                        Text(folder)
                    }
                }
            }

            Button("Add Folder…") {
                preference.addFolder()
            }
            .id("projects.addFolder")
            .listRowBackground(searchHighlightBackground("projects.addFolder", highlightedID: highlightedID))

            ForEach(ProjectFoldersStore.availableSuggestions, id: \.self) { suggestion in
                Button("Add \(URL(filePath: suggestion).lastPathComponent)") {
                    preference.addFolder(path: suggestion)
                }
            }
        }
    }
}

#Preview {
    Form {
        ProjectsSettingsSection()
    }
    .formStyle(.grouped)
    .frame(width: 380)
}
