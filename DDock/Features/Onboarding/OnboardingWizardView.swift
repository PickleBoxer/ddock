import SwiftUI

/// First-run setup: a centered 2-step flow (tool checklist, then preferences). Detect-and-inform
/// only - no auto-fix, never blocks the app (dismissible via `onDismiss` on either step, on top
/// of the window's native close button). Shown two ways: automatically at first launch (gated by
/// `OnboardingDisposition`), or any time via a manual button in `SettingsView` - this view has no
/// awareness of which triggered it. Design captured from a throwaway prototype on branch
/// `prototype/onboarding-wizard-ui` - see `.scratch/app-startup/issues/06-onboarding-wizard-ui.md`.
struct OnboardingWizardView: View {
    let container: Container
    var onDismiss: () -> Void

    @State private var step = 0
    @State private var tools: [Tool]?
    @State private var selectedEditorBundleID = OpenInService.selectedEditorBundleID
    @State private var selectedTerminalBundleID = OpenInService.selectedTerminalBundleID
    @State private var defaultFolderPath = ProjectsPreferences.defaultFolderPath

    private let contentWidth: CGFloat = 360

    private struct Tool: Identifiable {
        let id = UUID()
        let name: String
        let status: ToolStatus
        let installURL: URL
    }

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 4) {
                Text(step == 0 ? "Let's get DDock ready" : "Set your preferences")
                    .font(.title2.bold())
                Text(
                    step == 0
                        ? "DDock works best with these tools installed."
                        : "You can always change these later in Settings."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }

            if let tools {
                Text("Step \(step + 1) of 2").font(.caption).foregroundStyle(.tertiary)

                if step == 0 {
                    toolsStep(tools)
                } else {
                    preferencesStep
                }

                HStack {
                    if step == 1 {
                        Button("Back") { step = 0 }
                            .buttonStyle(.borderless)
                    }
                    Spacer()
                    Button(step == 0 ? "Next" : "Done") {
                        if step == 0 { step = 1 } else { onDismiss() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(width: contentWidth)
            } else {
                ProgressView()
                    .frame(height: 160)
            }

            Button("Not now, I'll fix this later") { onDismiss() }
                .buttonStyle(.borderless)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 460)
        .containerBackground(Theme.Materials.window, for: .window)
        .task {
            async let ddevStatus = container.toolchain.status(.ddev)
            async let homebrewStatus = container.toolchain.status(.homebrew)
            async let dockerStatus = container.toolchain.status(.docker)

            tools = await [
                Tool(name: "Homebrew", status: homebrewStatus, installURL: URL(string: "https://brew.sh")!),
                Tool(
                    name: "Docker",
                    status: dockerStatus,
                    installURL: URL(string: "https://www.docker.com/products/docker-desktop")!
                ),
                Tool(name: "DDEV", status: ddevStatus, installURL: URL(string: "https://ddev.com/get-started")!)
            ]
        }
    }

    private func toolsStep(_ tools: [Tool]) -> some View {
        VStack(spacing: 8) {
            ForEach(tools) { tool in
                toolRow(tool)
            }
        }
        .frame(width: contentWidth)
    }

    @ViewBuilder
    private func toolRow(_ tool: Tool) -> some View {
        let needsAction = tool.status != .ready

        HStack {
            Image(systemName: tool.status.symbolName)
                .foregroundStyle(tool.status.tint)
                .font(needsAction ? .title3 : .body)
            VStack(alignment: .leading, spacing: 1) {
                Text(tool.name).fontWeight(needsAction ? .semibold : .regular)
                Text(tool.status.caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if needsAction {
                Link(destination: tool.installURL) {
                    Text(tool.status == .unreachable ? "Open" : "Install…")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(Theme.Spacing.sm)
        .themedGlass(cornerRadius: Theme.Radius.md)
    }

    // Real macOS Form (Section, grouped style, visible labels) - explicitly width-constrained
    // and centered within the wizard, rather than stretching to fill it.
    private var preferencesStep: some View {
        Form {
            Section {
                Picker("Terminal", selection: terminalBinding) {
                    Text("Automatic").tag(String?.none)
                    ForEach(OpenInService.installedTerminals) { terminal in
                        Text(terminal.name).tag(terminal.bundleIdentifier as String?)
                    }
                }
                Picker("Code Editor", selection: editorBinding) {
                    ForEach(OpenInService.installedEditors) { editor in
                        Text(editor.name).tag(editor.bundleIdentifier as String?)
                    }
                }
                .disabled(OpenInService.installedEditors.isEmpty)

                LabeledContent("Projects Folder") {
                    HStack {
                        Text(defaultFolderPath ?? "Not Set").foregroundStyle(.secondary)
                        Button("Choose…") {
                            ProjectsPreferences.chooseDefaultFolder()
                            defaultFolderPath = ProjectsPreferences.defaultFolderPath
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: contentWidth, height: 160)
        .frame(maxWidth: .infinity, alignment: .center)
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

private extension ToolStatus {
    var symbolName: String {
        switch self {
        case .ready: "checkmark.circle.fill"
        case .unreachable: "exclamationmark.triangle.fill"
        case .notInstalled: "xmark.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .ready: .green
        case .unreachable: .yellow
        case .notInstalled: .secondary
        }
    }

    var caption: String {
        switch self {
        case .ready: "Ready"
        case .unreachable: "Installed, but not running"
        case .notInstalled: "Not installed"
        }
    }
}
