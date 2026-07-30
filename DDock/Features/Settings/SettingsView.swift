import SwiftUI

struct SettingsView: View {
    @State private var isDDEVInstalled = false
    @State private var isChecking = true
    @State private var isLaunchAtLoginEnabled = LaunchAtLoginService.isEnabled
    @State private var launchAtLoginError: String?
    @State private var selectedEditorBundleID = OpenInService.selectedEditorBundleID

    private var installedEditors: [OpenInService.CodeEditor] { OpenInService.installedEditors }

    var body: some View {
        Form {
            Section("System Information") {
                LabeledContent("DDEV") {
                    if isChecking {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label(
                            isDDEVInstalled ? "Installed" : "Not Found",
                            systemImage: isDDEVInstalled ? "checkmark.circle.fill" : "xmark.circle.fill"
                        )
                        .foregroundStyle(isDDEVInstalled ? .green : .red)
                    }
                }
            }

            Section {
                Toggle("Launch DDock at login", isOn: launchAtLoginBinding)
                if let launchAtLoginError {
                    Label(launchAtLoginError, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Code Editor") {
                // Only installed editors are offered as options - if the stored selection is no
                // longer among them (uninstalled since last chosen), no tag matches it and the
                // Picker shows nothing selected rather than a stale/ghost entry.
                Picker("Default Editor", selection: editorBinding) {
                    ForEach(installedEditors) { editor in
                        Text(editor.name).tag(editor.bundleIdentifier as String?)
                    }
                }
                .disabled(installedEditors.isEmpty)

                if installedEditors.isEmpty {
                    Text("No supported editors found")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(20)
        .task {
            isDDEVInstalled = await DDEVService.isInstalled()
            isChecking = false
        }
    }

    private var editorBinding: Binding<String?> {
        Binding(
            get: { selectedEditorBundleID },
            set: { newValue in
                selectedEditorBundleID = newValue
                OpenInService.selectedEditorBundleID = newValue
            }
        )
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
