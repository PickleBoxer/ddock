import Cocoa
import FinderSync

/// Paper-thin by design: only filesystem detection and menu population. Every action forwards to
/// DDock's own unsandboxed process via a `ddock://` URL - never writes a script, never touches
/// `DDEVService` itself.
///
/// Not `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` - `FIFinderSync` callbacks can run off the main
/// thread, so only `performAction(_:)` is explicitly `@MainActor`.
final class FinderSync: FIFinderSync {
    /// Duplicated from `ProjectsPreferences` - no shared framework exists between the two targets.
    private static let appGroupID = "group.com.DDock"
    private static let projectFoldersDefaultsKey = "ProjectsPreferences.projectFolders"
    private static let projectFoldersChangedNotification = "com.DDock.projectFoldersChanged"

    override init() {
        super.init()
        updateWatchedDirectories()

        // Darwin notifications, not NSDistributedNotificationCenter - sandbox-safe for
        // cross-process signaling. DDock posts this whenever projectFolders changes.
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                Unmanaged<FinderSync>.fromOpaque(observer).takeUnretainedValue().updateWatchedDirectories()
            },
            Self.projectFoldersChangedNotification as CFString,
            nil,
            .deliverImmediately
        )
    }

    /// Reassigning `directoryURLs` works live, confirmed against a real shipped extension - no
    /// restart needed.
    private func updateWatchedDirectories() {
        let folders = UserDefaults(suiteName: Self.appGroupID)?.stringArray(forKey: Self.projectFoldersDefaultsKey) ?? []
        FIFinderSyncController.default().directoryURLs = Set(folders.map { URL(fileURLWithPath: $0, isDirectory: true) })
    }

    /// Info/Configure, never both: exact-match only, hidden unless exactly one folder is targeted.
    /// Delete only makes sense once a project actually exists there.
    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        let menu = NSMenu(title: "")
        guard let targetURL = currentTargetURL(), isDirectory(targetURL) else { return menu }
        let configured = isConfigured(at: targetURL)

        let item = menu.addItem(
            withTitle: configured ? "DDEV Project Info" : "Configure DDEV Project",
            action: #selector(performAction(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.image = NSImage(named: "logo-ddev")

        if configured {
            let deleteItem = menu.addItem(
                withTitle: "Delete DDEV Project…",
                action: #selector(performDeleteAction(_:)),
                keyEquivalent: ""
            )
            deleteItem.target = self
            // Not a template image - those get force-recolored by the menu (e.g. to white on
            // highlight), which would erase this palette tint.
            let trashImage = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
            trashImage?.isTemplate = false
            deleteItem.image = trashImage?.withSymbolConfiguration(.init(paletteColors: [.systemRed]))
        }

        return menu
    }

    /// Re-queried fresh rather than stashed in `menu(for:)`'s `representedObject` - that value
    /// isn't guaranteed to survive the round-trip to the click across the process boundary.
    private func currentTargetURL() -> URL? {
        if let selected = FIFinderSyncController.default().selectedItemURLs(), selected.count == 1 {
            return selected.first
        }
        return FIFinderSyncController.default().targetedURL()
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
    }

    private func isConfigured(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.appending(path: ".ddev/config.yaml").path)
    }

    /// Not `@MainActor` on the method itself - an `@objc` method exposed that way traps if
    /// invoked off the main thread, which target-action dispatch here doesn't guarantee.
    @objc private func performAction(_ sender: NSMenuItem) {
        guard let targetURL = currentTargetURL(), isDirectory(targetURL),
              let url = (isConfigured(at: targetURL) ? FinderAction.info : FinderAction.config)
                  .url(forProjectAt: targetURL.path)
        else { return }
        Task { @MainActor in
            NSWorkspace.shared.open(url)
        }
    }

    /// The main app hosts its own confirmation dialog once this opens Project Detail - this
    /// extension never confirms anything itself.
    @objc private func performDeleteAction(_ sender: NSMenuItem) {
        guard let targetURL = currentTargetURL(), isDirectory(targetURL),
              let url = FinderAction.delete.url(forProjectAt: targetURL.path)
        else { return }
        Task { @MainActor in
            NSWorkspace.shared.open(url)
        }
    }
}
