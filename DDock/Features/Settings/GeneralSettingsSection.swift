import SwiftUI

struct GeneralSettingsSection: View {
    /// Kept in sync by hand with this section's `.id(_:)` anchors below - see `SettingsSearchIndex.swift`.
    static let searchEntries: [SettingsSearchEntry] = [
        .init(id: "general.ddevStatus", label: "DDEV Status", category: .general),
        .init(id: "general.checkEnvironment", label: "Check Environment", category: .general),
        .init(id: "general.launchAtLogin", label: "Launch DDock at Login", category: .general),
        .init(id: "general.projectListCollapseThreshold", label: "Projects Shown Before Collapsing", category: .general),
    ]

    let toolchain: Toolchain
    var onRunOnboarding: () -> Void
    var highlightedID: String?

    @State private var ddevStatus: ToolStatus?
    @State private var isLaunchAtLoginEnabled = LaunchAtLoginService.isEnabled
    @State private var launchAtLoginError: String?
    @State private var projectListCollapseThreshold = MenuBarListPreferences.projectListCollapseThreshold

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
            .id("general.ddevStatus")
            .listRowBackground(searchHighlightBackground("general.ddevStatus", highlightedID: highlightedID))

            Button("Check Environment…") { onRunOnboarding() }
                .id("general.checkEnvironment")
                .listRowBackground(searchHighlightBackground("general.checkEnvironment", highlightedID: highlightedID))

            Toggle("Launch DDock at login", isOn: launchAtLoginBinding)
                .id("general.launchAtLogin")
                .listRowBackground(searchHighlightBackground("general.launchAtLogin", highlightedID: highlightedID))
            if let launchAtLoginError {
                Label(launchAtLoginError, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.error)
            }

            Stepper(
                "Projects shown before collapsing: \(projectListCollapseThreshold)",
                value: projectListCollapseThresholdBinding, in: 1...10
            )
            .id("general.projectListCollapseThreshold")
            .listRowBackground(searchHighlightBackground("general.projectListCollapseThreshold", highlightedID: highlightedID))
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

    private var projectListCollapseThresholdBinding: Binding<Int> {
        Binding(
            get: { projectListCollapseThreshold },
            set: { newValue in
                projectListCollapseThreshold = newValue
                MenuBarListPreferences.projectListCollapseThreshold = newValue
            }
        )
    }
}

#Preview {
    Form {
        GeneralSettingsSection(toolchain: Container().toolchain, onRunOnboarding: {})
    }
    .formStyle(.grouped)
    .frame(width: 380)
}
