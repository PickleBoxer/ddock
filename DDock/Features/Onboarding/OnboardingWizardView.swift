import SwiftUI

/// First-run setup: a 3-step detect-and-inform flow (tool checklist, preferences, optional
/// sharing setup), never blocking.
struct OnboardingWizardView: View {
    let toolchain: Toolchain
    let shareProviderAvailability: ShareProviderAvailability
    var onDismiss: () -> Void

    private enum Step: Int, CaseIterable {
        case tools, preferences, sharing

        var title: String {
            switch self {
            case .tools: "Let's get DDock ready"
            case .preferences: "Set your preferences"
            case .sharing: "Set up sharing (optional)"
            }
        }

        var subtitle: String {
            switch self {
            case .tools: "DDock works best with these tools installed."
            case .preferences: "You can always change these later in Settings."
            case .sharing: "Lets \"Share via Tunnel\" use ngrok or Cloudflared. Skip this and set it up anytime in Settings > Sharing."
            }
        }

        var next: Step? { Step(rawValue: rawValue + 1) }
        var previous: Step? { Step(rawValue: rawValue - 1) }
    }

    @State private var step = Step.tools
    @State private var statuses: AllToolStatuses?
    @State private var editorTerminalState = EditorTerminalState()
    @State private var projectFoldersState = ProjectFoldersState()

    private let contentWidth: CGFloat = 360

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 4) {
                Text(step.title)
                    .font(.title2.bold())
                Text(step.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if let statuses {
                Text("Step \(step.rawValue + 1) of \(Step.allCases.count)").font(.caption).foregroundStyle(.tertiary)

                switch step {
                case .tools: toolsStep(statuses)
                case .preferences: preferencesStep
                case .sharing: sharingStep
                }

                HStack {
                    if step != .tools {
                        Button("Back") { step = step.previous ?? .tools }
                            .buttonStyle(.borderless)
                    }
                    Spacer()
                    Button(step.next == nil ? "Done" : "Next") {
                        if let next = step.next { step = next } else { onDismiss() }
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
        .task {
            await shareProviderAvailability.refresh()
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

    /// Install-only - credential setup lives in Settings > Sharing.
    private var sharingStep: some View {
        VStack(spacing: 8) {
            ForEach(DDEVTerminalCommand.ShareProvider.allCases, id: \.self) { provider in
                shareProviderRow(provider)
            }
        }
        .frame(width: contentWidth)
    }

    @ViewBuilder
    private func shareProviderRow(_ provider: DDEVTerminalCommand.ShareProvider) -> some View {
        let isAvailable = shareProviderAvailability.isAvailable(provider)

        HStack {
            Image(systemName: isAvailable ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isAvailable ? Theme.Colors.success : .secondary)
                .font(isAvailable ? .body : .title3)
            VStack(alignment: .leading, spacing: 1) {
                Text(provider.displayName).fontWeight(isAvailable ? .regular : .semibold)
                Text(isAvailable ? "Installed" : "Not installed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if shareProviderAvailability.installingProvider == provider {
                ProgressView().controlSize(.small)
            } else if !isAvailable {
                Button("Install…") {
                    Task { await shareProviderAvailability.install(provider) }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(shareProviderAvailability.installingProvider != nil)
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
    OnboardingWizardView(toolchain: Container().toolchain, shareProviderAvailability: Container().shareProviderAvailability, onDismiss: {})
}
