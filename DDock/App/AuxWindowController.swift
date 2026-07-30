import AppKit
import SwiftUI

/// Sizing behavior for a window hosting SwiftUI content.
enum AuxWindowSizing {
    case fixed(NSSize)
    case resizable(minSize: NSSize)
    /// Sized to the hosted SwiftUI content's ideal size.
    case autoFit
}

/// Lazily creates and reuses one `NSWindow` hosting a SwiftUI view.
@MainActor
final class AuxWindowController<Content: View> {
    private let title: String
    private let sizing: AuxWindowSizing
    private let content: () -> Content
    private var window: NSWindow?

    init(title: String, sizing: AuxWindowSizing, content: @escaping () -> Content) {
        self.title = title
        self.sizing = sizing
        self.content = content
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// Lets hosted content dismiss its own window (e.g. the onboarding wizard's "Not Now"/"Done"
    /// buttons), on top of the native close button every window already has.
    func close() {
        window?.close()
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: content())
        let window = NSWindow(contentViewController: hosting)
        window.title = title
        window.isReleasedWhenClosed = false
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
            // NSWindow(contentViewController:) sizes the window before SwiftUI has laid out the
            // content, so without this the window opens too small and clips it. Force a layout
            // pass now to get the real fitting size for the initial frame; sizingOptions keeps it
            // tracking content changes afterward.
            hosting.view.layoutSubtreeIfNeeded()
            window.setContentSize(hosting.view.fittingSize)
        }

        return window
    }
}
