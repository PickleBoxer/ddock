import Foundation
import Observation

/// Detection and Homebrew-backed install for the two optional share-provider binaries
/// (`ngrok`/`cloudflared`). One shared instance, not one per surface: installing either is a
/// whole-machine action, so Settings, every project's picker, and every "Share via Tunnel"
/// submenu must observe the same state.
@Observable
@MainActor
final class ShareProviderAvailability {
    private let ngrok: Ngrok
    private let cloudflared: Cloudflared
    private let homebrew: Homebrew

    struct ProviderStatus: Sendable {
        var isAvailable = false
        /// Whether the provider's own credentials are set up. Informational only - never gates
        /// provider selection anywhere.
        var isConfigured = false
    }

    private(set) var providerStatus: [DDEVTerminalCommand.ShareProvider: ProviderStatus] = [:]

    private(set) var installingProvider: DDEVTerminalCommand.ShareProvider?
    var installError: String?

    private(set) var isSavingNgrokAuthtoken = false
    var ngrokAuthtokenError: String?

    private(set) var verifyingProvider: DDEVTerminalCommand.ShareProvider?
    private var verificationResults: [DDEVTerminalCommand.ShareProvider: CredentialCheck] = [:]

    init(ngrok: Ngrok, cloudflared: Cloudflared, homebrew: Homebrew) {
        self.ngrok = ngrok
        self.cloudflared = cloudflared
        self.homebrew = homebrew
    }

    func isAvailable(_ provider: DDEVTerminalCommand.ShareProvider) -> Bool {
        providerStatus[provider]?.isAvailable ?? false
    }

    func isConfigured(_ provider: DDEVTerminalCommand.ShareProvider) -> Bool {
        providerStatus[provider]?.isConfigured ?? false
    }

    func refresh() async {
        async let ngrokStatus = ngrok.status()
        async let cloudflaredStatus = cloudflared.status()
        providerStatus[.ngrok] = ProviderStatus(
            isAvailable: await ngrokStatus == .ready,
            isConfigured: ngrok.isConfigured()
        )
        providerStatus[.cloudflared] = ProviderStatus(
            isAvailable: await cloudflaredStatus == .ready,
            isConfigured: cloudflared.isConfigured()
        )
    }

    func install(_ provider: DDEVTerminalCommand.ShareProvider) async {
        installingProvider = provider
        installError = nil
        do {
            try await homebrew.install(provider.rawValue, cask: provider.isHomebrewCask)
        } catch {
            installError = error.localizedDescription
        }
        installingProvider = nil
        await refresh()
    }

    /// Auto-verifies on a successful save.
    func setNgrokAuthtoken(_ token: String) async {
        isSavingNgrokAuthtoken = true
        ngrokAuthtokenError = nil
        do {
            try await ngrok.setAuthtoken(token)
        } catch {
            ngrokAuthtokenError = error.localizedDescription
        }
        isSavingNgrokAuthtoken = false
        await refresh()
        if ngrokAuthtokenError == nil {
            await verifyCredentials(.ngrok)
        }
    }

    func verificationResult(for provider: DDEVTerminalCommand.ShareProvider) -> CredentialCheck? {
        verificationResults[provider]
    }

    /// Contacts the provider's own servers, unlike `isConfigured`.
    func verifyCredentials(_ provider: DDEVTerminalCommand.ShareProvider) async {
        verifyingProvider = provider
        verificationResults[provider] = nil
        switch provider {
        case .ngrok:
            verificationResults[provider] = await ngrok.verifyAuthtoken()
        case .cloudflared:
            verificationResults[provider] = await cloudflared.verifyLogin()
        }
        verifyingProvider = nil
    }
}
