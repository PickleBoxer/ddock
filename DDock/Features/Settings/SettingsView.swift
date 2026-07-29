import SwiftUI

struct SettingsView: View {
    @State private var isDDEVInstalled = false
    @State private var isChecking = true
    @State private var isLaunchAtLoginEnabled = LaunchAtLoginService.isEnabled
    @State private var launchAtLoginError: String?

    var body: some View {
        Form {
            Section(header: Text("System Information").font(.headline)) {
                HStack {
                    Text("DDEV")
                    Spacer()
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
                    Text(launchAtLoginError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .padding(20)
        .task {
            isDDEVInstalled = await DDEVService.isInstalled()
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
