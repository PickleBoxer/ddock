import AppKit

/// The subset of `NSWorkspace`'s app-launching calls `TerminalLauncher`/`EditorLauncher` need - a
/// seam so those calls can be substituted independently of the URL-building/quoting logic around
/// them.
protocol AppOpening {
    @discardableResult
    func open(
        _ urls: [URL], withApplicationAt applicationURL: URL, configuration: NSWorkspace.OpenConfiguration
    ) async throws -> NSRunningApplication
    @discardableResult
    func open(_ url: URL) async throws -> NSRunningApplication
}

struct LiveAppOpener: AppOpening {
    func open(
        _ urls: [URL], withApplicationAt applicationURL: URL, configuration: NSWorkspace.OpenConfiguration
    ) async throws -> NSRunningApplication {
        try await NSWorkspace.shared.open(urls, withApplicationAt: applicationURL, configuration: configuration)
    }

    func open(_ url: URL) async throws -> NSRunningApplication {
        try await NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration())
    }
}
