import AppKit
import SwiftUI

/// Sizing behavior for a window hosting SwiftUI content.
enum AuxWindowSizing {
    case fixed(NSSize)
    case resizable(minSize: NSSize)
    /// Sized to the hosted SwiftUI content's ideal size.
    case autoFit
}

/// Every window `WindowRegistry` can show; `.projectDetail` is the only kind with several
/// simultaneous instances, keyed by project id.
enum WindowKind: Hashable {
    case projectList
    case about
    case settings
    case onboarding
    case projectDetail(DDEVProject.ID)

    /// Whether this window flips the app to `.regular` (Dock icon shown) while open.
    var isDockWorthy: Bool {
        switch self {
        case .projectList, .projectDetail: true
        case .about, .settings, .onboarding: false
        }
    }

    /// Whether the window's SwiftUI content persists across close/reopen, or rebuilds fresh.
    var retainsStateWhenClosed: Bool {
        switch self {
        case .projectList, .about, .settings, .onboarding: true
        case .projectDetail: false
        }
    }
}

/// Creates/reuses `NSWindow`s hosting SwiftUI content, keyed by `WindowKind`, and switches
/// `NSApp.activationPolicy` between `.regular`/`.accessory` based on which are open.
@MainActor
final class WindowRegistry: NSObject, NSWindowDelegate {
    private var windows: [WindowKind: NSWindow] = [:]

    /// Shows the window for `kind`, creating it via `content()` if not already open, or bringing
    /// the existing one forward otherwise. Returns whether a new window was created.
    @discardableResult
    func show<Content: View>(
        _ kind: WindowKind, title: String, sizing: AuxWindowSizing, content: () -> Content
    ) -> Bool {
        let isNew: Bool
        let window: NSWindow
        if let existing = windows[kind] {
            isNew = false
            window = existing
        } else {
            isNew = true
            window = makeWindow(title: title, sizing: sizing, content: content())
            window.delegate = self
            window.isReleasedWhenClosed = !kind.retainsStateWhenClosed
            windows[kind] = window
        }

        // Must happen before activating/ordering front, or the Dock icon can lag the window.
        if kind.isDockWorthy { NSApp.setActivationPolicy(.regular) }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        // activate(ignoringOtherApps:) is async from a menu-bar context, so this can land first.
        DispatchQueue.main.async { window.makeKeyAndOrderFront(nil) }
        return isNew
    }

    /// Lets hosted content dismiss its own window (e.g. the onboarding wizard's "Not Now"/"Done"
    /// buttons), on top of the native close button every window already has.
    func close(_ kind: WindowKind) {
        windows[kind]?.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let kind = windows.first(where: { $0.value === window })?.key
        else { return }
        if !kind.retainsStateWhenClosed { windows.removeValue(forKey: kind) }
        guard kind.isDockWorthy else { return }
        // isVisible is still true here; defer until the window has actually ordered out.
        DispatchQueue.main.async { [weak self] in self?.revertActivationPolicyIfNoDockWorthyWindowRemains() }
    }

    private func revertActivationPolicyIfNoDockWorthyWindowRemains() {
        let anyDockWorthyWindowOpen = windows.contains { $0.key.isDockWorthy && $0.value.isVisible }
        if !anyDockWorthyWindowOpen { NSApp.setActivationPolicy(.accessory) }
    }

    private func makeWindow<Content: View>(title: String, sizing: AuxWindowSizing, content: Content) -> NSWindow {
        let hosting = NSHostingController(rootView: content)
        let window = NSWindow(contentViewController: hosting)
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable]

        switch sizing {
        case .fixed(let size):
            window.setContentSize(size)
        case .resizable(let minSize):
            window.styleMask.insert(.resizable)
            window.setContentSize(minSize)
            window.contentMinSize = minSize
        case .autoFit:
            hosting.sizingOptions = [.intrinsicContentSize]
            // Without this, the window sizes before SwiftUI lays out content and opens too small.
            hosting.view.layoutSubtreeIfNeeded()
            window.setContentSize(hosting.view.fittingSize)
        }

        return window
    }
}
