import AppKit
import SwiftUI

@main
struct DDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some Scene {
        // Hands the environment's openWindow action to AppDelegate, whose own
        // applicationDidFinishLaunching (no View context of its own) needs it for the onboarding
        // auto-check. body is evaluated synchronously during app launch, ahead of that check's own
        // async Toolchain status calls, so this is set before it's needed.
        let _ = { appDelegate.openWindow = openWindow }()

        // `.window` style, not `.menu`: the panel hosts a scrollable project list with context
        // menus, which a real NSMenu can't reliably do - see docs/architecture.md.
        MenuBarExtra("DDock", image: "logo-ddev") {
            ProjectsStatusView(
                model: appDelegate.projectsModel,
                openProjectList: { openWindow(id: WindowID.projectList); NSApp.activateAfterOpeningWindow() },
                openSettings: { openWindow(id: WindowID.settings); NSApp.activateAfterOpeningWindow() },
                openAbout: { openWindow(id: WindowID.about); NSApp.activateAfterOpeningWindow() },
                quit: { NSApp.terminate(nil) }
            )
        }
        .menuBarExtraStyle(.window)
        .handlesExternalEvents(matching: [])

        // Dock-worthy - onAppear/onDisappear here, not inside ListView itself (an app-shell
        // concern, not a feature concern). .suppressed: none of these six Scenes should
        // auto-open at launch just for being declared first - only the menu bar item should
        // appear until the user (or the onboarding auto-check) explicitly opens one.
        // handlesExternalEvents(matching: []): without it, SwiftUI auto-opens the first scene
        // lacking this modifier for any external event (e.g. our ddock:// URLs) - this was why
        // Project List kept reopening on every Finder action.
        Window("Project List", id: WindowID.projectList) {
            ListView(model: appDelegate.projectsModel)
                .frame(minWidth: 620, minHeight: 420)
                .onAppear { appDelegate.dockWorthyWindowOpened() }
                .onDisappear { appDelegate.dockWorthyWindowClosed() }
                .task { await appDelegate.projectsModel.fetchProjects() }
                .refreshOnAppActivation { await appDelegate.projectsModel.fetchProjects() }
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

        // Keyed, several open side by side - unlike the singleton Windows above, closing one
        // fully tears down its SwiftUI state (see
        // .scratch/app-shell-simplification/research/10-windowgroup-for-keyed-semantics.md).
        WindowGroup(id: WindowID.projectDetail, for: DDEVProject.ID.self) { $projectID in
            if let projectID {
                ProjectDetailView(model: appDelegate.detailModel(for: projectID), ddevService: appDelegate.container.ddevService)
                    .frame(minWidth: 480, minHeight: 380)
                    .onAppear { appDelegate.dockWorthyWindowOpened() }
                    .onDisappear {
                        appDelegate.dockWorthyWindowClosed()
                        appDelegate.evictDetailModel(for: projectID)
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
