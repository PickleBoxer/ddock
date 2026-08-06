import AppKit
import SwiftUI

/// App shell: holds the composition root and the shared `ListModel`, tracks per-window state that
/// outlives any single window's `WindowGroup` instance, and does the two things left that have no
/// SwiftUI Scene equivalent - the Dock-icon visibility toggle and the fire-and-forget onboarding
/// check at launch. Window presentation itself is native `Window`/`WindowGroup` Scenes, declared
/// in `DDockApp` - not managed here.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Composition root - constructed once, injected explicitly wherever needed. Not `private` -
    /// `DDockApp`'s Scenes read `container.toolchain`/`container.ddevService` directly.
    let container = Container()

    /// Single shared instance - `ProjectsStatusView` (the menu bar panel) and `ListView` (the
    /// window) both read and refresh this same `ListModel`, so they never show conflicting data.
    /// `lazy`, not a plain `let`, since it now needs `container` (available only once `self` is
    /// fully constructed). Not `private` - `DDockApp`'s Scenes read it directly.
    lazy var projectsModel = ListModel(ddevService: container.ddevService)

    /// Captured from `DDockApp`'s `@Environment(\.openWindow)` - lets the onboarding auto-check
    /// below open a SwiftUI window despite running from `applicationDidFinishLaunching`, which has
    /// no View context of its own to read the environment action from.
    var openWindow: OpenWindowAction?

    /// Open Project Detail windows' models, keyed by project id - lets a list-triggered lifecycle
    /// action refresh the matching open detail window too (two-way refresh with `projectsModel`;
    /// see `.scratch/ddev-lifecycle-actions/issues/03-start-stop-restart-ux.md`). Entries are
    /// added in `detailModel(for:)` and evicted via the Project Detail `WindowGroup`'s
    /// `onDisappear` in `DDockApp`.
    private var openProjectDetailModels: [DDEVProject.ID: ProjectDetailModel] = [:]

    /// Count of visible Dock-worthy windows (Project List, Project Detail, Project Logs) - a
    /// counter, not a per-kind flag, since Project Detail/Logs can have several instances open at
    /// once; closing one must not drop the Dock icon while another's still open. Incremented/
    /// decremented via `onAppear`/`onDisappear` at each Dock-worthy Scene's declaration site in
    /// `DDockApp`, not inside the feature views themselves.
    private var dockWorthyWindowCount = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Dock-worthy windows flip NSApp to .regular, which exposes DDock to macOS's automatic
        // termination (regular apps with zero open windows can be silently killed) - closing the
        // last such window can hit that state before the revert back to .accessory runs. DDock
        // must never quit just because windows closed.
        ProcessInfo.processInfo.disableAutomaticTermination("DDock is a menu-bar utility; closing windows must not quit it")

        // Prefetch so the menu bar panel's first appearance shows loaded data instead of a
        // spinner - ProjectsStatusView's own onAppear still refetches on each open
        // (stale-while-revalidate).
        Task { await projectsModel.fetchProjects() }

        // Two-way refresh: a list-triggered lifecycle action also refreshes the matching open
        // Project Detail window, if any (the reverse direction is wired per-model in
        // detailModel(for:) below).
        projectsModel.refreshProjectDetail = { [weak self] projectID in
            await self?.openProjectDetailModels[projectID]?.fetchDetail()
        }

        // Detection never gates the menu bar item above - it always appears regardless of outcome.
        Task {
            if await OnboardingDisposition.shouldShowWizard(container: container) {
                openWindow?(id: WindowID.onboarding)
                NSApp.activateAfterOpeningWindow()
            }
        }
    }

    /// Looked up/created before the Project Detail `WindowGroup`'s content is shown - a fresh
    /// model (first open, or reopened after a full close) always needs its `refreshProjectList`
    /// wired; an already-open project's window reuses its existing model instance.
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

    /// Entry point for the Finder Sync Extension's forwarded actions
    /// (`ddock://finder-action?type=config&path=...` or `type=info`) - opened via `NSWorkspace`
    /// from the extension's own sandboxed process, since it stays paper-thin (detection + menu
    /// only) and never executes anything itself. See
    /// `.scratch/finder-context-menu/issues/08-service-handler-app-state-bridge.md`.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            handleFinderAction(url)
        }
    }

    private func handleFinderAction(_ url: URL) {
        guard url.scheme == "ddock", url.host == "finder-action",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems,
              let type = queryItems.first(where: { $0.name == "type" })?.value,
              let path = queryItems.first(where: { $0.name == "path" })?.value
        else { return }

        switch type {
        case "config":
            do {
                try OpenInService.openInTerminal(runningCommand: "ddev config", at: path)
            } catch {
                presentError(error)
            }
        case "info":
            Task { await handleInfoAction(path: path) }
        default:
            break
        }
    }

    /// Matches the extension's forwarded path against `fetchProjects()`'s `approot` - the only
    /// signal available once an action actually needs a resolved `DDEVProject`, unlike the
    /// extension's own synchronous filesystem check used purely for menu enablement. Falls back
    /// to the same terminal-opening mechanism the Config action uses, running `ddev describe`
    /// instead, when the folder is DDEV-configured but not yet known to `ddev list` (e.g. right
    /// after `ddev config` succeeds but `ddev start` hasn't run yet) - see
    /// `.scratch/finder-context-menu/issues/06-detection-and-fallback.md`.
    private func handleInfoAction(path: String) async {
        do {
            let projects = try await container.ddevService.fetchProjects()
            if let project = projects.first(where: { $0.approot == path }) {
                openWindow?(id: WindowID.projectDetail, value: project.id)
                NSApp.activateAfterOpeningWindow()
            } else {
                try OpenInService.openInTerminal(runningCommand: "ddev describe", at: path)
            }
        } catch {
            presentError(error)
        }
    }

    private func presentError(_ error: Error) {
        NSAlert(error: error).runModal()
    }

    func dockWorthyWindowOpened() {
        dockWorthyWindowCount += 1
        NSApp.setActivationPolicy(.regular)
    }

    func dockWorthyWindowClosed() {
        dockWorthyWindowCount = max(0, dockWorthyWindowCount - 1)
        if dockWorthyWindowCount == 0 {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}

/// Scene identifiers, shared between `DDockApp` (declaring each `Window`) and any call site that
/// opens one by id (`openWindow(id:)`/`dismissWindow(id:)`).
enum WindowID {
    static let projectList = "projectList"
    static let about = "about"
    static let settings = "settings"
    static let onboarding = "onboarding"
    static let projectDetail = "projectDetail"
}
