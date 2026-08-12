import SwiftUI

private enum SettingsGroup: String, CaseIterable, Identifiable {
    case general = "General"
    case apps = "Apps"
    case projects = "Projects"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .apps: "app"
        case .projects: "folder"
        }
    }
}

struct SettingsView: View {
    let toolchain: Toolchain
    var onRunOnboarding: () -> Void

    @Namespace private var selectionNamespace
    @State private var selectedGroup: SettingsGroup = .general

    // Matches OnboardingWizardView's fixed, centered content column.
    private let contentWidth: CGFloat = 380

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(SettingsGroup.allCases) { group in
                    tabButton(for: group)
                }
            }
            .padding(.top, Theme.Spacing.md)
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.sm)

            Form {
                switch selectedGroup {
                case .general:
                    GeneralSection(toolchain: toolchain, onRunOnboarding: onRunOnboarding)
                case .apps:
                    AppsSection()
                case .projects:
                    ProjectsSection()
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: contentWidth)
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private func tabButton(for group: SettingsGroup) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedGroup = group
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: group.systemImage)
                    .font(Theme.Typography.title)
                Text(group.rawValue)
                    .font(Theme.Typography.caption)
            }
            .frame(width: 76, height: 54)
            .background {
                if selectedGroup == group {
                    Color.clear
                        .themedGlass(.regular.tint(.accentColor), cornerRadius: Theme.Radius.md)
                        .matchedGeometryEffect(id: "selection", in: selectionNamespace)
                }
            }
            // Without this only the rendered glyphs catch clicks, not the transparent background.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Otherwise the window's initial key view lands here, leaving a permanent focus ring.
        .focusEffectDisabled()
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
