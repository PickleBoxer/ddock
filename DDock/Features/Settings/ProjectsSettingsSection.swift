import SwiftUI

struct ProjectsSettingsSection: View {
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
