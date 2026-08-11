import AppKit
import SwiftUI

extension View {
    /// Re-runs `action` when the app regains activation from a *different* app, not on
    /// switching between this app's own windows. Doesn't run `action` on appear - pair with a
    /// separate on-open fetch.
    func refreshOnAppActivation(_ action: @escaping () async -> Void) -> some View {
        task {
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
                await action()
            }
        }
    }
}
