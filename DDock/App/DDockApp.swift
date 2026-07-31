import SwiftUI

@main
struct DDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // `.window` style, not `.menu`: the panel hosts a scrollable project list with context
        // menus, which a real NSMenu can't reliably do - see docs/architecture.md.
        MenuBarExtra("DDock", systemImage: "shippingbox.fill") {
            ProjectsStatusView(
                model: appDelegate.projectsModel,
                openProjectList: appDelegate.showProjectList,
                openSettings: appDelegate.showSettings,
                openAbout: appDelegate.showAbout,
                quit: appDelegate.quit
            )
        }
        .menuBarExtraStyle(.window)
    }
}
