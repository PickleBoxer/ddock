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

    /// Same as `refreshOnAppActivation(_:)`, but only for a keyed, multi-instance window
    /// (Project Detail/Logs, one per project) - `title` is that window's own `navigationTitle`
    /// string. Without this, every open instance would refetch simultaneously on every
    /// activation, regardless of which one the user actually brought forward. `NSApp.keyWindow`
    /// is read fresh at the moment activation fires, not captured - it's a live AppKit property,
    /// not a snapshotted SwiftUI environment value.
    func refreshOnAppActivation(ifKeyWindowTitle title: String, _ action: @escaping () async -> Void) -> some View {
        refreshOnAppActivation {
            guard NSApp.keyWindow?.title == title else { return }
            await action()
        }
    }
}
