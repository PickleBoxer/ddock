import SwiftUI

/// First-run setup: a 2-step detect-and-inform flow (tool checklist, then preferences), never blocking.
struct OnboardingWizardView: View {
    let container: Container
    var onDismiss: () -> Void

    @State private var step = 0
    @State private var tools: [Tool]?
    @State private var editorTerminalState = EditorTerminalState()
    @State private var projectFoldersState = ProjectFoldersState()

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
        .task {
            let statuses = await container.toolchain.checkAll()
            tools = [
                Tool(name: "Homebrew", status: statuses.homebrew, installURL: URL(string: "https://brew.sh")!),
                Tool(
                    name: "Docker",
                    status: statuses.docker,
                    installURL: URL(string: "https://www.docker.com/products/docker-desktop")!
                ),
                Tool(name: "DDEV", status: statuses.ddev, installURL: URL(string: "https://ddev.com/get-started")!)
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

    // Width-constrained and centered, otherwise the grouped Form stretches to fill the wizard.
    private var preferencesStep: some View {
        Form {
            Section {
                Picker("Terminal", selection: $editorTerminalState.terminalBundleID) {
                    Text("Automatic").tag(String?.none)
                    ForEach(TerminalLauncher.installedTerminals) { terminal in
                        Text(terminal.name).tag(terminal.bundleIdentifier as String?)
                    }
                }
                Picker("Code Editor", selection: $editorTerminalState.editorBundleID) {
                    ForEach(EditorLauncher.installedEditors) { editor in
                        Text(editor.name).tag(editor.bundleIdentifier as String?)
                    }
                }
                .disabled(EditorLauncher.installedEditors.isEmpty)

                LabeledContent("Project Folders") {
                    HStack {
                        let count = projectFoldersState.folders.count
                        Text(count == 0 ? "None added" : "\(count) added")
                            .foregroundStyle(.secondary)
                        Button("Add…") {
                            projectFoldersState.addFolder()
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
