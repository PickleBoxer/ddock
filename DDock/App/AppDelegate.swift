import AppKit
import SwiftUI

/// App shell: composition root, shared `ListModel`, per-window state, Dock-icon visibility, and
/// the onboarding auto-check at launch. Windows themselves are `Window`/`WindowGroup` Scenes in
/// `DDockApp`.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Not `private` - `DDockApp`'s Scenes read `container.toolchain`/`container.ddevService` directly.
    let container = Container()

    /// Shared by `ListMenuBarView` and `ListView` so they never show conflicting data.
    lazy var projectsModel = ListModel(ddevService: container.ddevService)

    /// Captured from `DDockApp`'s environment so the launch-time onboarding check can open a window.
    var openWindow: OpenWindowAction?

    /// Open Project Detail windows' models, keyed by project id - enables two-way refresh with `projectsModel`.
    private var openProjectDetailModels: [DDEVProject.ID: ProjectDetailModel] = [:]

    /// A counter, not a per-kind flag, since Project Detail/Logs can have several instances open at once.
    var dockWorthyWindowCount = 0

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Regular apps with zero open windows can be silently killed by macOS; DDock must not quit just because windows closed.
        ProcessInfo.processInfo.disableAutomaticTermination("DDock is a menu-bar utility; closing windows must not quit it")

        Task { await projectsModel.fetchProjects() }

        projectsModel.refreshProjectDetail = { [weak self] projectID in
            await self?.openProjectDetailModels[projectID]?.fetchDetail()
        }

        Task {
            if await OnboardingLaunchPolicy.shouldShowWizard(container: container) {
                openWindow?(id: WindowID.onboarding)
                NSApp.activateAfterOpeningWindow()
            }
        }
    }

    func detailModel(for id: DDEVProject.ID) -> ProjectDetailModel {
        if let existing = openProjectDetailModels[id] {
            return existing
        }
        let model = ProjectDetailModel(projectName: id, ddevService: container.ddevService)
        model.refreshProjectList = { [weak self] in await self?.projectsModel.fetchProjects() }
        openProjectDetailModels[id] = model
        return model
    }

    func evictDetailModel(for id: DDEVProject.ID) {
        openProjectDetailModels.removeValue(forKey: id)
    }
}

enum WindowID {
    static let projectList = "projectList"
    static let about = "about"
    static let settings = "settings"
    static let onboarding = "onboarding"
    static let projectDetail = "projectDetail"
}
