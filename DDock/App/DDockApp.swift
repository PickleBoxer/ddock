import SwiftUI

@main
struct DDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Unused placeholder - App requires a Scene. AppDelegate owns everything shown.
        Settings {
            EmptyView()
        }
    }
}
