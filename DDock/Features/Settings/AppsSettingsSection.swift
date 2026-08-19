import SwiftUI

struct AppsSettingsSection: View {
    /// Kept in sync by hand with this section's `.id(_:)` anchors below - see `SettingsSearchIndex.swift`.
    static let searchEntries: [SettingsSearchEntry] = [
        .init(id: "apps.defaultEditor", label: "Default Editor", category: .apps),
        .init(id: "apps.preferredTerminal", label: "Preferred Terminal", category: .apps),
    ]

    var highlightedID: String?

    @State private var preference = EditorTerminalState()

    private var installedEditors: [KnownApp] { EditorLauncher.installedEditors }
    private var installedTerminals: [KnownApp] { TerminalLauncher.installedTerminals }

    var body: some View {
        Group {
            // A stored editor that's since been uninstalled matches no tag, so nothing shows selected.
            LabeledContent("Default Editor") {
                HStack {
                    Picker("", selection: $preference.editorBundleID) {
                        ForEach(installedEditors) { editor in
                            Text(editor.name).tag(editor.bundleIdentifier as String?)
                        }
                    }
                    .labelsHidden()
                    .disabled(installedEditors.isEmpty)

                    Button("Add…") {
                        if let editor = EditorLauncher.chooseCustomEditor() {
                            preference.editorBundleID = editor.bundleIdentifier
                        }
                    }
                }
            }
            .id("apps.defaultEditor")
            .listRowBackground(searchHighlightBackground("apps.defaultEditor", highlightedID: highlightedID))

            if installedEditors.isEmpty {
                Text("No supported editors found")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Here nil is a real choice, not just unset: it detects the OS default terminal at launch.
            Picker("Preferred Terminal", selection: $preference.terminalBundleID) {
                Text("Automatic").tag(String?.none)
                ForEach(installedTerminals) { terminal in
                    Text(terminal.name).tag(terminal.bundleIdentifier as String?)
                }
            }
            .id("apps.preferredTerminal")
            .listRowBackground(searchHighlightBackground("apps.preferredTerminal", highlightedID: highlightedID))
        }
    }
}

#Preview {
    Form {
        AppsSettingsSection()
    }
    .formStyle(.grouped)
    .frame(width: 380)
}
