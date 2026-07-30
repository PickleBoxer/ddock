import AppKit
import SwiftUI

/// Menu bar status item. Left-click shows `statusMenu`, right-click shows `contextMenu` — both
/// real `NSMenu`, not `NSPopover`. `MenuBarExtra` has no secondary-click hook.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?

    /// Composition root - constructed once, injected explicitly into whatever needs a tool
    /// service. See `Container` and `.scratch/app-startup/issues/04-composition-root-design.md`.
    private let container = Container()

    /// Single shared instance - `ProjectsStatusView` (the menu) and `ListView` (the window) both
    /// read and refresh this same `ListModel`, so they never show conflicting data. `lazy`, not a
    /// plain `let`, since it now needs `container` (available only once `self` is fully
    /// constructed).
    private lazy var projectsModel = ListModel(ddevService: container.ddevService)

    /// Opens one independent window per project - several can be open side by side, unlike the
    /// singleton `AuxWindowController` windows below.
    private lazy var projectDetailWindows = ProjectDetailWindowManager(ddevService: container.ddevService)

    private lazy var aboutWindow = AuxWindowController(
        title: "About DDock",
        sizing: .fixed(NSSize(width: 280, height: 160)),
        content: { AboutView() }
    )

    private lazy var settingsWindow = AuxWindowController(
        title: "DDock Settings",
        sizing: .autoFit,
        content: { [container] in SettingsView(ddevService: container.ddevService) }
    )

    private lazy var projectListWindow = AuxWindowController(
        title: "Project List",
        sizing: .resizable(minSize: NSSize(width: 520, height: 420)),
        content: { [projectsModel, projectDetailWindows] in ListView(model: projectsModel, detailWindows: projectDetailWindows) }
    )

    private lazy var contextMenu: NSMenu = {
        let menu = NSMenu()
        func item(_ title: String, action: Selector, key: String) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        item("Show Project List...", action: #selector(showProjectList), key: "p")
        item("About DDock", action: #selector(showAbout), key: "")
        menu.addItem(.separator())
        item("Settings...", action: #selector(showSettings), key: ",")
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
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "shippingbox.fill", accessibilityDescription: "DDock")
            button.image?.isTemplate = true
            button.action = #selector(handleStatusItemClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = statusItem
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
        projectListWindow.show()
        Task { await projectsModel.fetchProjects() }
    }

    @objc private func showAbout() {
        aboutWindow.show()
    }

    @objc private func showSettings() {
        settingsWindow.show()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
