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
        MenuBarExtra("DDock", image: "logo-ddev") {
            ListMenuBarView(
                store: appDelegate.projectStore,
                openProjectList: { openWindow(id: WindowID.projectList); NSApp.activateAfterOpeningWindow() },
                openSettings: { openWindow(id: WindowID.settings); NSApp.activateAfterOpeningWindow() },
                openAbout: { openWindow(id: WindowID.about); NSApp.activateAfterOpeningWindow() },
                quit: { NSApp.terminate(nil) }
            )
        }
        .menuBarExtraStyle(.window)
        .handlesExternalEvents(matching: [])

        // .suppressed: only the menu bar item appears at launch. handlesExternalEvents(matching: []):
        // otherwise SwiftUI auto-opens the first scene lacking it for any external event (e.g. ddock:// URLs).
        Window("Project List", id: WindowID.projectList) {
            ListView(store: appDelegate.projectStore)
                .frame(minWidth: 620, minHeight: 420)
                .onAppear { appDelegate.dockWorthyWindowOpened() }
                .onDisappear { appDelegate.dockWorthyWindowClosed() }
                .task { await appDelegate.projectStore.fetchProjects() }
                .refreshOnAppActivation { await appDelegate.projectStore.fetchProjects() }
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 620, height: 420)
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

        Window("DDock Settings", id: WindowID.settings) {
            SettingsView(
                toolchain: appDelegate.container.toolchain,
                onRunOnboarding: { openWindow(id: WindowID.onboarding); NSApp.activateAfterOpeningWindow() }
            )
            .frame(width: 480, height: 380)
            .windowResizeBehavior(.disabled)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .handlesExternalEvents(matching: [])

        Window("Welcome to DDock", id: WindowID.onboarding) {
            OnboardingWizardView(
                container: appDelegate.container,
                onDismiss: { dismissWindow(id: WindowID.onboarding) }
            )
            .windowResizeBehavior(.disabled)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .handlesExternalEvents(matching: [])

        // Keyed, several open side by side - unlike the singleton Windows, closing one fully tears down its state.
        WindowGroup(id: WindowID.projectDetail, for: DDEVProject.ID.self) { $projectID in
            if let projectID {
                ProjectDetailView(
                    store: appDelegate.projectStore, projectName: projectID, ddevService: appDelegate.container.ddevService
                )
                    .frame(minWidth: 480, minHeight: 380)
                    .onAppear { appDelegate.dockWorthyWindowOpened() }
                    .onDisappear {
                        appDelegate.dockWorthyWindowClosed()
                        appDelegate.projectStore.evictDetail(for: projectID)
                    }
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
                    selectedService: request.selectedService, ddevService: appDelegate.container.ddevService
                )
                .frame(minWidth: 560, minHeight: 420)
                .onAppear { appDelegate.dockWorthyWindowOpened() }
                .onDisappear { appDelegate.dockWorthyWindowClosed() }
            }
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 560, height: 420)
        .defaultLaunchBehavior(.suppressed)
        .handlesExternalEvents(matching: [])
    }
}
