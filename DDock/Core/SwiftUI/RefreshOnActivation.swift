import AppKit
import SwiftUI

extension View {
    /// Runs `action` every time the app regains activation from a *different* app
    /// (`NSApplication.didBecomeActiveNotification`) - not when merely switching between this
    /// app's own windows, which never means external state could have changed. Deliberately
    /// doesn't run `action` immediately - callers already have their own on-open fetch (`.task`/
    /// `.task(id:)`); this only adds the *recurring* half, so combining the two never double-
    /// fetches on open. Zero recurring cost while inactive: no timer, just a `.task`-scoped
    /// `for await` over the async notification sequence, cancelled automatically the moment this
    /// view disappears - see `docs/architecture.md`.
    func refreshOnAppActivation(_ action: @escaping () async -> Void) -> some View {
        task {
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
                await action()
            }
        }
    }
}
