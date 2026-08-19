import SwiftUI

struct GeneralSettingsSection: View {
    /// Kept in sync by hand with this section's `.id(_:)` anchors below - see `SettingsSearchIndex.swift`.
    static let searchEntries: [SettingsSearchEntry] = [
        .init(id: "general.ddevStatus", label: "DDEV Status", category: .general),
        .init(id: "general.dockerStatus", label: "Docker Status", category: .general),
        .init(id: "general.homebrewStatus", label: "Homebrew Status", category: .general),
        .init(id: "general.checkEnvironment", label: "Check Environment", category: .general),
        .init(id: "general.launchAtLogin", label: "Launch DDock at Login", category: .general),
        .init(id: "general.projectListCollapseThreshold", label: "Projects Shown Before Collapsing", category: .general),
    ]

    let toolchain: Toolchain
    var onRunOnboarding: () -> Void
    var highlightedID: String?

    @State private var ddevStatus: ToolStatus?
    @State private var dockerStatus: ToolStatus?
    @State private var homebrewStatus: ToolStatus?
    @State private var isLaunchAtLoginEnabled = LaunchAtLoginService.isEnabled
    @State private var launchAtLoginError: String?
    @State private var projectListCollapseThreshold = MenuBarListPreferences.projectListCollapseThreshold

    var body: some View {
        Group {
            ToolStatusRow(id: "general.ddevStatus", label: "DDEV", status: ddevStatus, highlightedID: highlightedID) {
                Task { await locate(.ddev) }
            }
            ToolStatusRow(id: "general.dockerStatus", label: "Docker", status: dockerStatus, highlightedID: highlightedID) {
                Task { await locate(.docker) }
            }
            ToolStatusRow(id: "general.homebrewStatus", label: "Homebrew", status: homebrewStatus, highlightedID: highlightedID) {
                Task { await locate(.homebrew) }
            }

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
        .task { await refreshStatuses() }
    }

    private func refreshStatuses() async {
        let statuses = await toolchain.checkAll()
        ddevStatus = statuses.ddev
        dockerStatus = statuses.docker
        homebrewStatus = statuses.homebrew
    }

    /// Lets the user manually point at a tool's executable when auto-detection can't find it -
    /// e.g. installed somewhere never added to the login shell's `PATH`.
    private func locate(_ tool: Toolchain.Tool) async {
        guard ToolPathOverrides.choose(for: tool.executableName) != nil else { return }
        await refreshStatuses()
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

/// A tool's readiness plus, once auto-detection has failed, a way to manually point at its
/// executable - shared by DDEV/Docker/Homebrew's rows above.
struct ToolStatusRow: View {
    let id: String
    let label: String
    let status: ToolStatus?
    let highlightedID: String?
    let onLocate: () -> Void

    var body: some View {
        LabeledContent(label) {
            HStack(spacing: 8) {
                if let status {
                    Label(status.caption, systemImage: status.symbolName)
                        .foregroundStyle(status.tint)
                    if case .notInstalled = status {
                        Button("Locate…", action: onLocate)
                            .controlSize(.small)
                    }
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        }
        .id(id)
        .listRowBackground(searchHighlightBackground(id, highlightedID: highlightedID))
    }
}

#Preview {
    Form {
        GeneralSettingsSection(toolchain: Container().toolchain, onRunOnboarding: {})
    }
    .formStyle(.grouped)
    .frame(width: 380)
}
