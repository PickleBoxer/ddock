import Foundation
import Observation

/// Detection and Homebrew-backed install for the two optional share-provider binaries
/// (`ngrok`/`cloudflared`). A single shared instance, not one per surface: installing either is a
/// whole-machine action, not scoped to one project, so Settings' picker, every project's own
/// picker, and every "Share via Tunnel" submenu must all observe the same in-flight/installed
/// state rather than each keeping a stale copy.
@Observable
@MainActor
final class ShareProviderAvailability {
    private let ngrok: Ngrok
    private let cloudflared: Cloudflared
    private let homebrew: Homebrew

    private(set) var ngrokAvailable = false
    private(set) var cloudflaredAvailable = false
    private(set) var installingProvider: DDEVTerminalCommand.ShareProvider?
    var installError: String?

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

    func refresh() async {
        async let ngrokStatus = ngrok.status()
        async let cloudflaredStatus = cloudflared.status()
        ngrokAvailable = await ngrokStatus == .ready
        cloudflaredAvailable = await cloudflaredStatus == .ready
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
}
