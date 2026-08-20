import SwiftUI

/// DDEV's sharing config (`ddev config global --share-default-provider`) plus detecting/
/// installing the `ngrok`/`cloudflared` binaries and their credentials.
struct ShareSettingsSection: View {
    /// Kept in sync by hand with this section's `.id(_:)` anchors below - see `SettingsSearchIndex.swift`.
    static let searchEntries: [SettingsSearchEntry] = [
        .init(id: "sharing.shareDefaultProvider", label: "Default Share Provider", category: .sharing),
        .init(id: "sharing.ngrokInstall", label: "ngrok Installed", category: .sharing),
        .init(id: "sharing.ngrokAuthtoken", label: "ngrok Authtoken", category: .sharing),
        .init(id: "sharing.cloudflaredInstall", label: "Cloudflared Installed", category: .sharing),
        .init(id: "sharing.cloudflaredLogin", label: "Cloudflared Login", category: .sharing),
    ]

    let ddev: any GlobalConfigExecuting
    let shareProviderAvailability: ShareProviderAvailability
    var highlightedID: String?

    @State private var state: GlobalConfigState
    @State private var ngrokAuthtoken = ""
    @State private var openInError: LaunchError?

    init(
        ddev: any GlobalConfigExecuting, shareProviderAvailability: ShareProviderAvailability,
        operationLock: ProjectOperationLock, projectListing: any ProjectListing, highlightedID: String? = nil
    ) {
        self.ddev = ddev
        self.shareProviderAvailability = shareProviderAvailability
        self.highlightedID = highlightedID
        _state = State(initialValue: GlobalConfigState(ddev: ddev, operationLock: operationLock, projectListing: projectListing))
    }

    var body: some View {
        Group {
            Section("Default Provider") {
                LabeledContent("Default Share Provider") {
                    loadableValue {
                        Picker("", selection: shareDefaultProviderBinding) {
                            ForEach(DDEVTerminalCommand.ShareProvider.allCases, id: \.self) { provider in
                                Text(provider.displayName).tag(provider.rawValue)
                                    .disabled(!shareProviderAvailability.isAvailable(provider))
                            }
                        }
                        .labelsHidden()
                    }
                }
                .id("sharing.shareDefaultProvider")
                .listRowBackground(searchHighlightBackground("sharing.shareDefaultProvider", highlightedID: highlightedID))

                VStack(alignment: .leading, spacing: 4) {
                    Text(selectedShareProvider.setupHint)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                    Link("Learn more about sharing", destination: DDEVTerminalCommand.ShareProvider.setupDocsURL)
                        .font(Theme.Typography.caption)
                }

                if let errorMessage = state.errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.error)
                }
            }

            Section("ngrok") {
                installRow(.ngrok)
                    .id("sharing.ngrokInstall")
                    .listRowBackground(searchHighlightBackground("sharing.ngrokInstall", highlightedID: highlightedID))

                if shareProviderAvailability.isAvailable(.ngrok) {
                    ngrokAuthtokenRow
                        .id("sharing.ngrokAuthtoken")
                        .listRowBackground(searchHighlightBackground("sharing.ngrokAuthtoken", highlightedID: highlightedID))
                }
            }

            Section("Cloudflared") {
                installRow(.cloudflared)
                    .id("sharing.cloudflaredInstall")
                    .listRowBackground(searchHighlightBackground("sharing.cloudflaredInstall", highlightedID: highlightedID))

                if shareProviderAvailability.isAvailable(.cloudflared) {
                    cloudflaredLoginRow
                        .id("sharing.cloudflaredLogin")
                        .listRowBackground(searchHighlightBackground("sharing.cloudflaredLogin", highlightedID: highlightedID))
                }
            }

            if let installError = shareProviderAvailability.installError {
                Label(installError, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.error)
            }
        }
        .task { await state.load() }
        .task { await shareProviderAvailability.refresh() }
        // Re-checks state when returning from `cloudflared tunnel login` in Terminal - a detached
        // Terminal window gives no completion callback.
        .refreshOnAppActivation { await shareProviderAvailability.refresh() }
        .openInErrorAlert($openInError)
    }

    @ViewBuilder
    private func loadableValue<Value: View>(@ViewBuilder _ value: () -> Value) -> some View {
        if state.isLoading {
            ProgressView()
                .controlSize(.small)
        } else {
            value()
        }
    }

    /// Resolves an empty stored value to ngrok, matching `shareDefaultProviderBinding`.
    private var selectedShareProvider: DDEVTerminalCommand.ShareProvider {
        DDEVTerminalCommand.ShareProvider(rawValue: shareDefaultProviderBinding.wrappedValue) ?? .ngrok
    }

    /// An empty stored value means never explicitly set - ddev falls back to ngrok.
    private var shareDefaultProviderBinding: Binding<String> {
        Binding(
            get: { state.shareDefaultProvider.isEmpty ? DDEVTerminalCommand.ShareProvider.ngrok.rawValue : state.shareDefaultProvider },
            set: { newValue in
                state.shareDefaultProvider = newValue
                Task { await state.apply(.shareDefaultProvider, value: newValue) }
            }
        )
    }

    private func installRow(_ provider: DDEVTerminalCommand.ShareProvider) -> some View {
        LabeledContent("Installed") {
            HStack {
                statusLabel(shareProviderAvailability.isAvailable(provider))
                if shareProviderAvailability.installingProvider == provider {
                    ProgressView().controlSize(.small)
                } else if !shareProviderAvailability.isAvailable(provider) {
                    Button("Install via Homebrew") {
                        Task { await shareProviderAvailability.install(provider) }
                    }
                    .disabled(shareProviderAvailability.installingProvider != nil)
                }
            }
        }
    }

    private func statusLabel(_ isReady: Bool) -> some View {
        Label(isReady ? "Yes" : "No", systemImage: isReady ? "checkmark.circle.fill" : "xmark.circle")
            .foregroundStyle(isReady ? Theme.Colors.success : .secondary)
            .font(Theme.Typography.caption)
    }

    @ViewBuilder
    private func verifyButton(_ provider: DDEVTerminalCommand.ShareProvider) -> some View {
        if shareProviderAvailability.verifyingProvider == provider {
            ProgressView().controlSize(.small)
        } else {
            Button("Verify") {
                Task { await shareProviderAvailability.verifyCredentials(provider) }
            }
            .disabled(shareProviderAvailability.verifyingProvider != nil)
        }
    }

    /// Reflects the verification result once one exists; falls back to `isConfigured` before
    /// then. The failure reason lives in a tooltip, not on-screen text.
    private func credentialStatusLabel(_ provider: DDEVTerminalCommand.ShareProvider) -> some View {
        let isValid: Bool
        let tooltip: String
        switch shareProviderAvailability.verificationResult(for: provider) {
        case .valid:
            isValid = true
            tooltip = "Verified working."
        case .invalid(let message):
            isValid = false
            tooltip = message
        case nil:
            isValid = shareProviderAvailability.isConfigured(provider)
            tooltip = ""
        }
        return statusLabel(isValid).help(tooltip)
    }

    private var ngrokAuthtokenRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("Authtoken") {
                HStack {
                    credentialStatusLabel(.ngrok)
                    if shareProviderAvailability.isConfigured(.ngrok) {
                        verifyButton(.ngrok)
                    }
                }
            }
            HStack {
                SecureField("Paste your ngrok authtoken", text: $ngrokAuthtoken)
                    .textFieldStyle(.roundedBorder)
                if shareProviderAvailability.isSavingNgrokAuthtoken {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Save") {
                        let token = ngrokAuthtoken
                        ngrokAuthtoken = ""
                        Task { await shareProviderAvailability.setNgrokAuthtoken(token) }
                    }
                    .disabled(ngrokAuthtoken.isEmpty)
                }
            }
            if let error = shareProviderAvailability.ngrokAuthtokenError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.error)
            }
        }
    }

    /// `cloudflared tunnel login` is handed off to the user's own Terminal, like `ddev share`/
    /// `ddev ssh` - it opens a browser OAuth flow with no timeout in this app's shell execution.
    private var cloudflaredLoginRow: some View {
        LabeledContent("Login") {
            HStack {
                if shareProviderAvailability.isConfigured(.cloudflared) {
                    credentialStatusLabel(.cloudflared)
                    verifyButton(.cloudflared)
                } else {
                    Button("Log In via Terminal") {
                        Task {
                            await $openInError.capturingError { () async throws(LaunchError) in
                                try await TerminalLauncher.open(
                                    runningCommand: "cloudflared tunnel login",
                                    at: FileManager.default.homeDirectoryForCurrentUser.path
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
