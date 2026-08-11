import AppKit

extension NSApplication {
    /// `openWindow` doesn't activate the app or make the new window key by itself.
    func activateAfterOpeningWindow() {
        activate()
    }
}
