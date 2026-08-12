import SwiftUI

/// First-run setup: a 2-step detect-and-inform flow (tool checklist, then preferences), never blocking.
struct OnboardingWizardView: View {
    let toolchain: Toolchain
    var onDismiss: () -> Void

    @State private var step = 0
    @State private var statuses: AllToolStatuses?
    @State private var editorTerminalState = EditorTerminalState()
    @State private var projectFoldersState = ProjectFoldersState()

    private let contentWidth: CGFloat = 360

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

            if let statuses {
                Text("Step \(step + 1) of 2").font(.caption).foregroundStyle(.tertiary)

                if step == 0 {
                    toolsStep(statuses)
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
            statuses = await toolchain.checkAll()
        }
    }

    private func toolsStep(_ statuses: AllToolStatuses) -> some View {
        VStack(spacing: 8) {
            ForEach(Toolchain.Tool.allCases, id: \.self) { tool in
                toolRow(tool, status: statuses.status(for: tool))
            }
        }
        .frame(width: contentWidth)
    }

    @ViewBuilder
    private func toolRow(_ tool: Toolchain.Tool, status: ToolStatus) -> some View {
        let needsAction = status != .ready

        HStack {
            Image(systemName: status.symbolName)
                .foregroundStyle(status.tint)
                .font(needsAction ? .title3 : .body)
            VStack(alignment: .leading, spacing: 1) {
                Text(tool.displayName).fontWeight(needsAction ? .semibold : .regular)
                Text(status.caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if needsAction {
                Link(destination: tool.installURL) {
                    Text(status == .unreachable ? "Open" : "Install…")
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

#Preview {
    OnboardingWizardView(toolchain: Container().toolchain, onDismiss: {})
}
