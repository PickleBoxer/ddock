import SwiftUI

/// A native `Settings` scene, not a `Window` - the Tab API gives the standard macOS Settings
/// toolbar-tab chrome for free instead of a hand-rolled selection pill.
struct SettingsView: View {
    let toolchain: Toolchain
    var onRunOnboarding: () -> Void

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                Form {
                    GeneralSection(toolchain: toolchain, onRunOnboarding: onRunOnboarding)
                }
                .formStyle(.grouped)
            }
            Tab("Apps", systemImage: "app") {
                Form {
                    AppsSection()
                }
                .formStyle(.grouped)
            }
            Tab("Projects", systemImage: "folder") {
                Form {
                    ProjectsSection()
                }
                .formStyle(.grouped)
            }
        }
    }
}

private struct GeneralSection: View {
    let toolchain: Toolchain
    var onRunOnboarding: () -> Void

    @State private var ddevStatus: ToolStatus?
    @State private var isLaunchAtLoginEnabled = LaunchAtLoginService.isEnabled
    @State private var launchAtLoginError: String?

    var body: some View {
        Group {
            LabeledContent("DDEV") {
                if let ddevStatus {
                    Label(ddevStatus.caption, systemImage: ddevStatus.symbolName)
                        .foregroundStyle(ddevStatus.tint)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            Button("Check Environment…") { onRunOnboarding() }

            Toggle("Launch DDock at login", isOn: launchAtLoginBinding)
            if let launchAtLoginError {
                Label(launchAtLoginError, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.error)
            }
        }
        .task {
            ddevStatus = await toolchain.status(.ddev)
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { isLaunchAtLoginEnabled },
            set: { newValue in
                do {
                    try LaunchAtLoginService.setEnabled(newValue)
                    isLaunchAtLoginEnabled = newValue
                    launchAtLoginError = nil
                } catch {
                    launchAtLoginError = error.localizedDescription
                }
            }
        )
    }
}

#Preview {
    Form {
        GeneralSection(toolchain: Container().toolchain, onRunOnboarding: {})
    }
    .formStyle(.grouped)
    .frame(width: 380)
}

private struct AppsSection: View {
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
        }
    }
}

#Preview {
    Form {
        AppsSection()
    }
    .formStyle(.grouped)
    .frame(width: 380)
}

private struct ProjectsSection: View {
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

            ForEach(ProjectFoldersStore.availableSuggestions, id: \.self) { suggestion in
                Button("Add \(URL(filePath: suggestion).lastPathComponent)") {
                    preference.addFolder(path: suggestion)
                }
            }
        }
    }
}
