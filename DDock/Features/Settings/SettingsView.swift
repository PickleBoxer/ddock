import SwiftUI

struct SettingsView: View {
    let ddevService: DDEVService
    var onRunOnboarding: () -> Void

    @State private var isDDEVInstalled = false
    @State private var isChecking = true
    @State private var isLaunchAtLoginEnabled = LaunchAtLoginService.isEnabled
    @State private var launchAtLoginError: String?
    @State private var selectedEditorBundleID = OpenInService.selectedEditorBundleID
    @State private var selectedTerminalBundleID = OpenInService.selectedTerminalBundleID
    @State private var defaultFolderPath = ProjectsPreferences.defaultFolderPath

    private var installedEditors: [OpenInService.KnownApp] { OpenInService.installedEditors }
    private var installedTerminals: [OpenInService.KnownApp] { OpenInService.installedTerminals }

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

                Button("Check Environment…") { onRunOnboarding() }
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

            Section("Terminal") {
                // "Automatic" (nil) detects the OS default terminal at launch time - unlike the
                // editor, nil is a meaningful, intentional choice here, not just unset/stale.
                Picker("Preferred Terminal", selection: terminalBinding) {
                    Text("Automatic").tag(String?.none)
                    ForEach(installedTerminals) { terminal in
                        Text(terminal.name).tag(terminal.bundleIdentifier as String?)
                    }
                }
            }

            // Inert today - no consumer until a future "create a new DDEV project" feature reads
            // it. Editable here anyway, matching Terminal/Editor's not-onboarding-only precedent.
            Section("Projects") {
                LabeledContent("Default Folder") {
                    HStack {
                        Text(defaultFolderPath ?? "Not Set")
                            .foregroundStyle(defaultFolderPath == nil ? .secondary : .primary)
                        Button("Choose…") {
                            ProjectsPreferences.chooseDefaultFolder()
                            defaultFolderPath = ProjectsPreferences.defaultFolderPath
                        }
                    }
                }
            }
        }
        .padding(20)
        .task {
            isDDEVInstalled = await ddevService.status() == .ready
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

    private var terminalBinding: Binding<String?> {
        Binding(
            get: { selectedTerminalBundleID },
            set: { newValue in
                selectedTerminalBundleID = newValue
                OpenInService.selectedTerminalBundleID = newValue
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
