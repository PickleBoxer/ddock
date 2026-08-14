import AppKit
import SwiftUI

/// A pushed `NavigationStack` destination, not a standalone window.
struct ServiceDetailView: View {
    let projectName: String
    let name: String
    let service: DDEVServiceDetail
    let allServiceNames: [String]
    @Environment(\.openWindow) private var openWindow

    private var isRunning: Bool { service.isRunning }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    TintedIcon(
                        systemImage: "square.stack.3d.up.fill",
                        tint: isRunning ? Theme.Colors.success : .secondary,
                        size: 60
                    )
                    Text(name)
                        .font(.title2)
                        .bold()
                    Text(service.status.capitalized)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Spacing.sm)
            }

            Section {
                LabeledContent("Image", value: service.image)
                LabeledContent("Exposed Ports", value: service.exposedPorts)
                LabeledContent("Host Ports", value: service.hostPorts)
                if let httpURL = service.httpURL, let url = URL(string: httpURL) {
                    LabeledContent("HTTP URL") {
                        Link(httpURL, destination: url)
                    }
                }
                if let httpsURL = service.httpsURL, let url = URL(string: httpsURL) {
                    LabeledContent("HTTPS URL") {
                        Link(httpsURL, destination: url)
                    }
                }
            }

            Section {
                Button {
                    openWindow(value: ProjectLogsRequest(
                        projectName: projectName,
                        services: allServiceNames.sorted(),
                        selectedService: name
                    ))
                    NSApp.activateAfterOpeningWindow()
                } label: {
                    Label("View Logs", systemImage: "doc.text.magnifyingglass")
                }
                // `ddev logs` fails outright against a stopped service rather than auto-starting
                // it (unlike Xdebug/XHGui/SSH/share) - gated per-service, not per-project, since a
                // project can be running overall with one container crashed or stopped.
                .disabled(!isRunning)
                .help(isRunning ? "" : RunningRequirement.tooltip)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(name)
        .navigationSubtitle("\(projectName) › Services")
    }
}

#Preview {
    NavigationStack {
        ServiceDetailView(
            projectName: "myproject",
            name: "web",
            service: DDEVServiceDetail(
                shortName: "web",
                fullName: "ddev-myproject-web",
                image: "ddev/ddev-webserver:20240101",
                status: "running",
                exposedPorts: "80,443",
                hostPorts: "32771,32772",
                httpURL: "http://myproject.ddev.site",
                httpsURL: "https://myproject.ddev.site",
                virtualHost: "myproject.ddev.site",
                describeInfo: nil,
                describeURLPort: nil
            ),
            allServiceNames: ["web", "db"]
        )
    }
}
