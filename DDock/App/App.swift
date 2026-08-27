import AppKit
import SwiftUI

@main
struct DDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some Scene {
        // Hands the environment's openWindow action to AppDelegate for its launch-time onboarding check.
        let _ = { appDelegate.openWindow = openWindow }()

        // `.window`, not `.menu`: hosts a scrollable list with context menus, which NSMenu can't.
        // MenuBarExtra's label ignores .resizable()/.frame() on custom images and renders the
        // NSImage at its native size, so the NSImage itself is pre-scaled before wrapping it.
        MenuBarExtra {
            ListMenuBarView(
                store: appDelegate.projectStore,
                ddev: appDelegate.container.ddev,
                operationLock: appDelegate.container.operationLock,
                openProjectList: { openWindow(id: WindowID.projectList); NSApp.activateAfterOpeningWindow() },
                openAddonManager: { openWindow(id: WindowID.addonManager); NSApp.activateAfterOpeningWindow() },
                openSettings: { openWindow(id: WindowID.settings); NSApp.activateAfterOpeningWindow() },
                checkEnvironment: { openWindow(id: WindowID.onboarding); NSApp.activateAfterOpeningWindow() },
                openAbout: { openWindow(id: WindowID.about); NSApp.activateAfterOpeningWindow() },
                quit: { NSApp.terminate(nil) }
            )
        } label: {
            Image(nsImage: .menuBarIcon)
        }
        .menuBarExtraStyle(.window)
        .handlesExternalEvents(matching: [])

        // .suppressed: only the menu bar item appears at launch. handlesExternalEvents(matching: []):
        // otherwise SwiftUI auto-opens the first scene lacking it for any external event (e.g. ddock:// URLs).
        Window("Project List", id: WindowID.projectList) {
            ListView(store: appDelegate.projectStore)
                .frame(minWidth: 620, minHeight: 420)
                .dockWorthyWindow(appDelegate)
                .task { await appDelegate.projectStore.fetchProjects() }
                .refreshOnAppActivation { await appDelegate.projectStore.fetchProjects() }
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 620, height: 420)
        .defaultLaunchBehavior(.suppressed)
        .handlesExternalEvents(matching: [])

        // Singleton, not a keyed WindowGroup like Project Detail/Logs - an in-window project
        // picker lets you switch which project you're managing add-ons for without closing it.
        Window("Add-ons", id: WindowID.addonManager) {
            AddonManagerView(projectStore: appDelegate.projectStore, addonStore: appDelegate.addonStore)
                .dockWorthyWindow(appDelegate)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 600, height: 560)
        .defaultLaunchBehavior(.suppressed)
        .handlesExternalEvents(matching: [])

        Window("About DDock", id: WindowID.about) {
            AboutView()
                .frame(width: 280, height: 160)
                .windowResizeBehavior(.disabled)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .handlesExternalEvents(matching: [])

        // A plain Window, not a Settings scene - confirmed live (screenshots by exact window ID)
        // that SwiftUI's Settings scene applies a more restrictive window style on this OS: no
        // working minimize/zoom (only close), and .searchable renders as a full-width row below
        // a centered title instead of inline with it. A Window gets the standard title bar Apple's
        // own "Adding a search interface to your app" doc shows: title left, search field inline
        // top-right, all three traffic lights functional - matching System Settings.app. The ⌘,
        // shortcut and app-menu item Settings gave for free are replicated below via
        // `CommandGroup(replacing: .appSettings)`.
        Window("Settings", id: WindowID.settings) {
            SettingsView(
                toolchain: appDelegate.container.toolchain,
                ddev: appDelegate.container.ddev,
                shareProviderAvailability: appDelegate.container.shareProviderAvailability,
                operationLock: appDelegate.container.operationLock,
                projectListing: appDelegate.projectStore,
                onRunOnboarding: { openWindow(id: WindowID.onboarding); NSApp.activateAfterOpeningWindow() }
            )
            .frame(minWidth: 560, idealWidth: 560, maxWidth: 900, minHeight: 420, idealHeight: 420, maxHeight: 700)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .handlesExternalEvents(matching: [])
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { openWindow(id: WindowID.settings) }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }

        Window("Welcome to DDock", id: WindowID.onboarding) {
            OnboardingWizardView(
                toolchain: appDelegate.container.toolchain,
                shareProviderAvailability: appDelegate.container.shareProviderAvailability,
                onDismiss: { dismissWindow(id: WindowID.onboarding) }
            )
            .windowResizeBehavior(.disabled)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .handlesExternalEvents(matching: [])

        // Keyed, several open side by side. Deliberately doesn't evict `projectStore`'s
        // describe-wave/snapshots cache on close - `ProjectDetailView`'s own `.task(id:)` always
        // re-fetches fresh on open regardless of what's cached (`Loadable` never skips a fetch
        // just because a value already exists), so evicting on close bought no freshness, only a
        // guaranteed blank reload on every reopen of a project you'd already looked at.
        WindowGroup(id: WindowID.projectDetail, for: DDEVProjectRecord.ID.self) { $projectID in
            if let projectID {
                ProjectDetailView(
                    store: appDelegate.projectStore, addonStore: appDelegate.addonStore, ddev: appDelegate.container.ddev,
                    projectName: projectID
                )
                    .frame(minWidth: 480, minHeight: 380)
                    .dockWorthyWindow(appDelegate)
            }
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 480, height: 380)
        .defaultLaunchBehavior(.suppressed)
        .handlesExternalEvents(matching: [])

        WindowGroup(id: "projectLogs", for: ProjectLogsRequest.self) { $request in
            if let request {
                ProjectLogsView(
                    projectName: request.projectName, services: request.services,
                    selectedService: request.selectedService, ddev: appDelegate.container.ddev
                )
                .frame(minWidth: 560, minHeight: 420)
                .dockWorthyWindow(appDelegate)
            }
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 560, height: 420)
        .defaultLaunchBehavior(.suppressed)
        .handlesExternalEvents(matching: [])
    }
}

private extension NSImage {
    // MenuBarExtra's label renders custom images at their native NSImage size, ignoring any
    // .resizable()/.frame() modifiers applied in SwiftUI, so the NSImage itself must be pre-scaled.
    // Copied first: NSImage(named:) returns a shared cached instance also used elsewhere
    // (e.g. ProjectDetailView's framework logo), so mutating it in place would resize that too.
    // `static let`, not `var` - computed once and reused, rather than re-copying and re-scaling
    // on every `MenuBarExtra` label re-render.
    static let menuBarIcon: NSImage = {
        guard let source = NSImage(named: "logo-ddev"), let image = source.copy() as? NSImage else {
            return NSImage()
        }
        let height: CGFloat = 18
        image.size = NSSize(width: height * image.size.width / image.size.height, height: height)
        return image
    }()
}
