import AppKit
import SwiftUI

/// Opens one independent, non-modal window per project - unlike `AuxWindowController` (a single
/// reusable window per controller instance), several projects' detail windows can be open side by
/// side at once, keyed by `DDEVProject.id`. Each window gets a fresh `ProjectDetailView` -
/// `isReleasedWhenClosed` stays at its default (`true`), so closing one and reopening the same
/// project fetches again, matching the previous sheet's fresh-instance-per-presentation behavior.
@MainActor
final class ProjectDetailWindowManager: NSObject, NSWindowDelegate {
    private var windows: [DDEVProject.ID: NSWindow] = [:]
    private let ddevService: DDEVService

    init(ddevService: DDEVService) {
        self.ddevService = ddevService
    }

    func show(_ project: DDEVProject) {
        if let existing = windows[project.id] {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        let hosting = NSHostingController(
            rootView: ProjectDetailView(projectName: project.name, ddevService: ddevService)
        )
        let window = NSWindow(contentViewController: hosting)
        window.title = project.name
        window.identifier = NSUserInterfaceItemIdentifier(project.id)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 480, height: 380))
        window.contentMinSize = NSSize(width: 480, height: 380)
        window.delegate = self

        windows[project.id] = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let id = window.identifier?.rawValue else { return }
        windows.removeValue(forKey: id)
    }
}
