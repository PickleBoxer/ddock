import AppKit
import SwiftUI
import UserNotifications

/// App shell: composition root, shared `ProjectStore`, per-window state, Dock-icon visibility, and
/// the onboarding auto-check at launch. Windows themselves are `Window`/`WindowGroup` Scenes in
/// `DDockApp`.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Not `private` - `DDockApp`'s Scenes read `container.toolchain`/`container.ddev` directly.
    let container = Container()

    /// Shared by every List/Project Detail window so none of them ever show conflicting data.
    lazy var projectStore = ProjectStore(
        ddev: container.ddev, shareProviderAvailability: container.shareProviderAvailability, operationLock: container.operationLock
    )

    /// The Add-ons window's catalog/installed state - separate from `projectStore` since the
    /// catalog is global, not per-project.
    lazy var addonStore = AddonStore(ddev: container.ddev, operationLock: container.operationLock)

    /// Captured from `DDockApp`'s environment so the launch-time onboarding check can open a window.
    var openWindow: OpenWindowAction?

    /// A set of window-instance ids, not a per-kind flag, since Project Detail/Logs can have several instances open at once.
    var dockWorthyWindowIDs: Set<UUID> = []

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Regular apps with zero open windows can be silently killed by macOS; DDock must not quit just because windows closed.
        ProcessInfo.processInfo.disableAutomaticTermination("DDock is a menu-bar utility; closing windows must not quit it")

        Task { await projectStore.fetchProjects() }
        Task { await container.shareProviderAvailability.refresh() }
        UNUserNotificationCenter.current().delegate = self
        Task { await CompletionNotifier.requestAuthorizationIfNeeded() }

        Task {
            if await OnboardingLaunchPolicy.shouldShowWizard(container: container) {
                openWindow?(id: WindowID.onboarding)
                NSApp.activateAfterOpeningWindow()
            }
        }
    }
}

enum WindowID {
    static let projectList = "projectList"
    static let about = "about"
    static let onboarding = "onboarding"
    static let projectDetail = "projectDetail"
    static let addonManager = "addonManager"
    static let settings = "settings"
}
