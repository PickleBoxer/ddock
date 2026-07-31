import AppKit

extension NSApplication {
    /// `openWindow` doesn't activate the app or make the new window key by itself - confirmed
    /// both empirically and via Apple's "cooperative activation" docs (see
    /// `.scratch/app-shell-simplification/research/10-windowgroup-for-keyed-semantics.md`). Call
    /// this right after every `openWindow(...)` call site.
    func activateAfterOpeningWindow() {
        activate()
    }
}
