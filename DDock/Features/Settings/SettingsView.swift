import SwiftUI

struct SettingsView: View {
    @AppStorage("launchAtLogin") private var launchAtLogin: Bool = false
    @State private var isDDEVInstalled = false
    @State private var isChecking = true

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
                Toggle("Launch DDock at login", isOn: $launchAtLogin)
            }
        }
        .padding(20)
        .task {
            isDDEVInstalled = await DDEVService.isInstalled()
            isChecking = false
        }
    }
}
