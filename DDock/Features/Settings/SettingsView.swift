import SwiftUI

private enum SettingsGroup: String, CaseIterable, Identifiable {
    case general = "General"
    case integrations = "Integrations"
    case projects = "Projects"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .integrations: "puzzlepiece.extension"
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
                case .integrations:
                    IntegrationsSection()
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
            // Without this, an unselected tab's transparent background doesn't catch clicks -
            // only the rendered icon/text glyphs do, so most of the 76x54 box misses.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Otherwise the window's initial key-view lands here, leaving a permanent system focus
        // ring around General - selection is already shown by the highlight, this isn't needed.
        .focusEffectDisabled()
    }
}

private struct GeneralSection: View {
    let toolchain: Toolchain
    var onRunOnboarding: () -> Void

    @State private var isDDEVInstalled = false
    @State private var isChecking = true
    @State private var isLaunchAtLoginEnabled = LaunchAtLoginService.isEnabled
    @State private var launchAtLoginError: String?

    var body: some View {
        Group {
            LabeledContent("DDEV") {
                if isChecking {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Label(
                        isDDEVInstalled ? "Installed" : "Not Found",
                        systemImage: isDDEVInstalled ? "checkmark.circle.fill" : "xmark.circle.fill"
                    )
                    .foregroundStyle(isDDEVInstalled ? Theme.Colors.success : Theme.Colors.error)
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
            isDDEVInstalled = await toolchain.status(.ddev) == .ready
            isChecking = false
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

private struct IntegrationsSection: View {
    @State private var selectedEditorBundleID = OpenInService.selectedEditorBundleID
    @State private var selectedTerminalBundleID = OpenInService.selectedTerminalBundleID

    private var installedEditors: [OpenInService.KnownApp] { OpenInService.installedEditors }
    private var installedTerminals: [OpenInService.KnownApp] { OpenInService.installedTerminals }

    var body: some View {
        Group {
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

            // "Automatic" (nil) detects the OS default terminal at launch time - unlike the
            // editor, nil is a meaningful, intentional choice here, not just unset/stale.
            Picker("Preferred Terminal", selection: terminalBinding) {
                Text("Automatic").tag(String?.none)
                ForEach(installedTerminals) { terminal in
                    Text(terminal.name).tag(terminal.bundleIdentifier as String?)
                }
            }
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
}

private struct ProjectsSection: View {
    @State private var folders = ProjectsPreferences.projectFolders

    var body: some View {
        Group {
            if folders.isEmpty {
                Text("No project folders added yet")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(folders, id: \.self) { folder in
                    LabeledContent {
                        Button {
                            ProjectsPreferences.removeFolder(path: folder)
                            folders = ProjectsPreferences.projectFolders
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
                ProjectsPreferences.addFolder()
                folders = ProjectsPreferences.projectFolders
            }

            ForEach(ProjectsPreferences.availableSuggestions, id: \.self) { suggestion in
                Button("Add \(URL(filePath: suggestion).lastPathComponent)") {
                    ProjectsPreferences.addFolder(path: suggestion)
                    folders = ProjectsPreferences.projectFolders
                }
            }
        }
    }
}
