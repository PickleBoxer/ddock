import AppKit
import SwiftUI

/// Menu bar status item. Left-click shows `statusMenu`, right-click shows `contextMenu` — both
/// real `NSMenu`, not `NSPopover`. `MenuBarExtra` has no secondary-click hook.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?

    /// Composition root - constructed once, injected explicitly wherever needed.
    private let container = Container()

    /// Single shared instance - `ProjectsStatusView` (the menu) and `ListView` (the window) both
    /// read and refresh this same `ListModel`, so they never show conflicting data. `lazy`, not a
    /// plain `let`, since it now needs `container` (available only once `self` is fully
    /// constructed).
    private lazy var projectsModel = ListModel(ddevService: container.ddevService)

    /// Open Project Detail windows' models, keyed by project id - lets a list-triggered lifecycle
    /// action refresh the matching open detail window too (two-way refresh with `projectsModel`;
    /// see `.scratch/ddev-lifecycle-actions/issues/03-start-stop-restart-ux.md`). Entries are
    /// added in `openProjectDetail(_:)` and evicted via `WindowRegistry`'s `onClose` hook.
    private var openProjectDetailModels: [DDEVProject.ID: ProjectDetailModel] = [:]

    private lazy var contextMenu: NSMenu = {
        let menu = NSMenu()
        func item(_ title: String, action: Selector, key: String) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        item("Show Project List...", action: #selector(showProjectList), key: "p")
        item("About DDock", action: #selector(showAbout), key: "")
        menu.addItem(.separator())
        item("Settings...", action: #selector(showSettings), key: ",")
        item("Check Environment…", action: #selector(showOnboardingWizard), key: "")
        menu.addItem(.separator())
        item("Quit DDock", action: #selector(quit), key: "q")
        return menu
    }()

    /// Custom-view status item on top, plain `NSMenuItem` below for native highlighting. Shows
    /// DDock status generally - just the project list for now, room to grow.
    private lazy var statusMenu: NSMenu = {
        let menu = NSMenu()
        menu.delegate = self

        let statusItem = NSMenuItem()
        let hosting = NSHostingView(rootView: ProjectsStatusView(model: projectsModel))
        hosting.frame = NSRect(x: 0, y: 0, width: 280, height: 260)
        statusItem.view = hosting
        menu.addItem(statusItem)

        menu.addItem(.separator())
        menu.addItem(withTitle: "Open Project List...", action: #selector(showProjectList), keyEquivalent: "").target = self

        return menu
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // WindowRegistry flips NSApp to .regular while a Dock-worthy window is open, which
        // exposes DDock to macOS's automatic termination (regular apps with zero open windows
        // can be silently killed) - closing the last such window can hit that state before the
        // revert back to .accessory runs. DDock must never quit just because windows closed.
        ProcessInfo.processInfo.disableAutomaticTermination("DDock is a menu-bar utility; closing windows must not quit it")

        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "shippingbox.fill", accessibilityDescription: "DDock")
            button.image?.isTemplate = true
            button.action = #selector(handleStatusItemClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = statusItem

        // Prefetch so the first menu/window open shows loaded data instead of a spinner -
        // menuWillOpen(_:)/showProjectList() still refetch on each open (stale-while-revalidate).
        Task { await projectsModel.fetchProjects() }

        // Two-way refresh: a list-triggered lifecycle action also refreshes the matching open
        // Project Detail window, if any (the reverse direction is wired per-model in
        // openProjectDetail(_:) below).
        projectsModel.refreshProjectDetail = { [weak self] projectID in
            await self?.openProjectDetailModels[projectID]?.fetchDetail()
        }

        // Detection never gates the status item above - it always appears regardless of outcome.
        Task {
            if await OnboardingDisposition.shouldShowWizard(container: container) {
                showOnboardingWizard()
            }
        }
    }

    @objc private func handleStatusItemClick(_ sender: Any?) {
        let menu = NSApp.currentEvent?.type == .rightMouseUp ? contextMenu : statusMenu
        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        Task { await projectsModel.fetchProjects() }
    }

    @objc private func showProjectList() {
        container.windowRegistry.show(
            .projectList, title: "Project List", sizing: .resizable(minSize: NSSize(width: 520, height: 420))
        ) { [projectsModel, weak self] in
            ListView(model: projectsModel, openProjectDetail: { self?.openProjectDetail($0) })
        }
        Task { await projectsModel.fetchProjects() }
    }

    @objc private func showAbout() {
        container.windowRegistry.show(.about, title: "About DDock", sizing: .fixed(NSSize(width: 280, height: 160))) {
            AboutView()
        }
    }

    @objc private func showSettings() {
        container.windowRegistry.show(
            .settings, title: "DDock Settings", sizing: .fixed(NSSize(width: 480, height: 380))
        ) { [container, weak self] in
            SettingsView(ddevService: container.ddevService, onRunOnboarding: { self?.showOnboardingWizard() })
        }
    }

    @objc private func showOnboardingWizard() {
        container.windowRegistry.show(.onboarding, title: "Welcome to DDock", sizing: .autoFit) { [container, weak self] in
            OnboardingWizardView(container: container, onDismiss: { self?.closeOnboardingWizard() })
        }
    }

    private func closeOnboardingWizard() {
        container.windowRegistry.close(.onboarding)
    }

    /// Several project-detail windows can be open side by side, unlike the singleton kinds above.
    /// The model is looked up/created and wired *before* `WindowRegistry.show` - that call skips
    /// its `content` closure entirely when the window's already open, so wiring inside it would
    /// never re-run, but a fresh model (first open, or reopened after a full close) always needs it.
    private func openProjectDetail(_ project: DDEVProject) {
        let detailModel: ProjectDetailModel
        if let existing = openProjectDetailModels[project.id] {
            detailModel = existing
        } else {
            detailModel = ProjectDetailModel(projectName: project.name, ddevService: container.ddevService)
            detailModel.refreshProjectList = { [weak self] in await self?.projectsModel.fetchProjects() }
            openProjectDetailModels[project.id] = detailModel
        }

        container.windowRegistry.show(
            .projectDetail(project.id), title: project.name, sizing: .resizable(minSize: NSSize(width: 480, height: 380)),
            onClose: { [weak self] in self?.openProjectDetailModels.removeValue(forKey: project.id) }
        ) { [weak self] in
            ProjectDetailView(model: detailModel, openProjectLogs: { services, selectedService in
                self?.openProjectLogs(projectName: project.name, services: services, selectedService: selectedService)
            })
        }
    }

    /// Several project-logs windows can be open side by side, same as Project Detail. Unlike
    /// that window, this one owns its own model - nothing else needs to reach into it, so there's
    /// no tracking dictionary or `onClose` handler to wire.
    private func openProjectLogs(projectName: String, services: [String], selectedService: String) {
        container.windowRegistry.show(
            .projectLogs(projectName), title: "\(projectName) — Logs",
            sizing: .resizable(minSize: NSSize(width: 560, height: 420))
        ) { [ddevService = container.ddevService] in
            ProjectLogsView(
                projectName: projectName, services: services, selectedService: selectedService,
                ddevService: ddevService
            )
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
