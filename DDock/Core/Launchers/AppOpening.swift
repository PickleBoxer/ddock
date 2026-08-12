import AppKit

/// The subset of `NSWorkspace`'s app-launching calls `TerminalLauncher` needs - a seam so those
/// calls can be substituted independently of the URL-building/quoting logic around them.
protocol AppOpening {
    func open(_ urls: [URL], withApplicationAt applicationURL: URL, configuration: NSWorkspace.OpenConfiguration)
    func open(_ url: URL) -> Bool
}

struct LiveAppOpener: AppOpening {
    func open(_ urls: [URL], withApplicationAt applicationURL: URL, configuration: NSWorkspace.OpenConfiguration) {
        NSWorkspace.shared.open(urls, withApplicationAt: applicationURL, configuration: configuration)
    }

    func open(_ url: URL) -> Bool {
        NSWorkspace.shared.open(url)
    }
}
