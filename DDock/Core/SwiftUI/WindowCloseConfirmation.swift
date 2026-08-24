import AppKit
import SwiftUI

extension View {
    /// Gates a window's close button/⌘W behind `shouldBlock` - if it returns `true` when the user
    /// attempts to close, the close is refused and `onAttemptedClose` runs instead (typically
    /// staging a confirmation dialog); the caller is then responsible for calling `window.close()`
    /// itself once the user actually decides to proceed. No SwiftUI-native modifier exposes this -
    /// confirmed against Apple's own `NSWindowDelegate.windowShouldClose(_:)` docs, which is the
    /// only hook that can refuse a close before it happens - so this is the smallest AppKit bridge
    /// for that one capability (ADR-0013).
    func windowCloseConfirmation(shouldBlock: @escaping () -> Bool, onAttemptedClose: @escaping (NSWindow) -> Void) -> some View {
        background(WindowCloseInterceptor(shouldBlock: shouldBlock, onAttemptedClose: onAttemptedClose))
    }
}

private struct WindowCloseInterceptor: NSViewRepresentable {
    var shouldBlock: () -> Bool
    var onAttemptedClose: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView { NSView(frame: .zero) }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.shouldBlock = shouldBlock
        context.coordinator.onAttemptedClose = onAttemptedClose
        guard let window = nsView.window, window.delegate !== context.coordinator else { return }
        context.coordinator.previousDelegate = window.delegate
        window.delegate = context.coordinator
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Forwards every delegate message it doesn't itself implement to whatever delegate the
    /// window already had, so installing this never silently steals other window behavior
    /// (state restoration and the like) that SwiftUI's own `Window` scene may have wired up.
    final class Coordinator: NSObject, NSWindowDelegate {
        var shouldBlock: () -> Bool = { false }
        var onAttemptedClose: (NSWindow) -> Void = { _ in }
        /// AppKit always sends delegate messages on the main thread in practice, but Swift 6 has
        /// no way to know that from `NSWindowDelegate`'s plain `weak var` shape - `unsafe` reflects
        /// that gap, not an actual concurrency risk.
        nonisolated(unsafe) weak var previousDelegate: NSWindowDelegate?

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            guard shouldBlock() else { return true }
            onAttemptedClose(sender)
            return false
        }

        override nonisolated func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || (previousDelegate?.responds(to: selector) ?? false)
        }

        override nonisolated func forwardingTarget(for selector: Selector!) -> Any? {
            super.responds(to: selector) ? nil : previousDelegate
        }
    }
}
