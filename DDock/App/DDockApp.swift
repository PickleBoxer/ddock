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
        MenuBarExtra("DDock", systemImage: "shippingbox.fill") {
            ProjectsStatusView(
                model: appDelegate.projectsModel,
                openProjectList: { openWindow(id: WindowID.projectList); NSApp.activateAfterOpeningWindow() },
                openSettings: { openWindow(id: WindowID.settings); NSApp.activateAfterOpeningWindow() },
                openAbout: { openWindow(id: WindowID.about); NSApp.activateAfterOpeningWindow() },
                quit: { NSApp.terminate(nil) }
            )
        }
        .menuBarExtraStyle(.window)

        // Dock-worthy - onAppear/onDisappear here, not inside ListView itself (an app-shell
        // concern, not a feature concern). .suppressed: none of these six Scenes should
        // auto-open at launch just for being declared first - only the menu bar item should
        // appear until the user (or the onboarding auto-check) explicitly opens one.
        Window("Project List", id: WindowID.projectList) {
            ListView(model: appDelegate.projectsModel)
                .frame(minWidth: 520, minHeight: 420)
                .onAppear {
                    appDelegate.dockWorthyWindowOpened()
                    Task { await appDelegate.projectsModel.fetchProjects() }
                }
                .onDisappear { appDelegate.dockWorthyWindowClosed() }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 520, height: 420)
        .defaultLaunchBehavior(.suppressed)

        Window("About DDock", id: WindowID.about) {
            AboutView()
                .frame(width: 280, height: 160)
                .windowResizeBehavior(.disabled)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)

        Window("DDock Settings", id: WindowID.settings) {
            SettingsView(
                toolchain: appDelegate.container.toolchain,
                onRunOnboarding: { openWindow(id: WindowID.onboarding); NSApp.activateAfterOpeningWindow() }
            )
            .frame(width: 480, height: 380)
            .windowResizeBehavior(.disabled)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)

        Window("Welcome to DDock", id: WindowID.onboarding) {
            OnboardingWizardView(
                container: appDelegate.container,
                onDismiss: { dismissWindow(id: WindowID.onboarding) }
            )
            .windowResizeBehavior(.disabled)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)

        // Keyed, several open side by side - unlike the singleton Windows above, closing one
        // fully tears down its SwiftUI state (see
        // .scratch/app-shell-simplification/research/10-windowgroup-for-keyed-semantics.md).
        WindowGroup(id: "projectDetail", for: DDEVProject.ID.self) { $projectID in
            if let projectID {
                ProjectDetailView(model: appDelegate.detailModel(for: projectID))
                    .frame(minWidth: 480, minHeight: 380)
                    .onAppear { appDelegate.dockWorthyWindowOpened() }
                    .onDisappear {
                        appDelegate.dockWorthyWindowClosed()
                        appDelegate.evictDetailModel(for: projectID)
                    }
            }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 480, height: 380)
        .defaultLaunchBehavior(.suppressed)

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
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 560, height: 420)
        .defaultLaunchBehavior(.suppressed)
    }
}
