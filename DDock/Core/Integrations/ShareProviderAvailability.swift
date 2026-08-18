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

    private(set) var ngrokAvailable = false
    private(set) var cloudflaredAvailable = false
    /// Whether each provider's own credentials are set up. Informational only - never gates
    /// provider selection anywhere.
    private(set) var ngrokConfigured = false
    private(set) var cloudflaredConfigured = false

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
        switch provider {
        case .ngrok: ngrokAvailable
        case .cloudflared: cloudflaredAvailable
        }
    }

    func isConfigured(_ provider: DDEVTerminalCommand.ShareProvider) -> Bool {
        switch provider {
        case .ngrok: ngrokConfigured
        case .cloudflared: cloudflaredConfigured
        }
    }

    func refresh() async {
        async let ngrokStatus = ngrok.status()
        async let cloudflaredStatus = cloudflared.status()
        ngrokAvailable = await ngrokStatus == .ready
        cloudflaredAvailable = await cloudflaredStatus == .ready
        ngrokConfigured = ngrok.isConfigured()
        cloudflaredConfigured = cloudflared.isConfigured()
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
