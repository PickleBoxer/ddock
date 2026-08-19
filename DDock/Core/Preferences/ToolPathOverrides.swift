import AppKit

/// A manually-chosen fallback path per tool, for installs that `ExecutablePathResolver`'s fixed
/// paths and `which` (against the login shell's resolved `PATH`) both miss - e.g. a binary dropped
/// somewhere never added to that `PATH`. Keyed by the tool's executable name, matching
/// `ExecutablePathResolver.toolName`.
enum ToolPathOverrides {
    static func path(for toolName: String) -> String? {
        UserDefaults.standard.string(forKey: defaultsKey(for: toolName))
    }

    /// Lets the user manually point at a tool's executable when auto-detection can't find it.
    /// Returns `nil` if the user cancels.
    @MainActor
    static func choose(for toolName: String) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.urls.first else { return nil }
        UserDefaults.standard.set(url.path, forKey: defaultsKey(for: toolName))
        return url.path
    }

    private static func defaultsKey(for toolName: String) -> String {
        "ToolPathOverrides.\(toolName)"
    }
}
