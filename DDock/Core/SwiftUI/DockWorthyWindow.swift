import SwiftUI

private struct DockWorthyWindowModifier: ViewModifier {
    let appDelegate: AppDelegate
    @State private var windowID = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { appDelegate.dockWorthyWindowOpened(windowID) }
            .onDisappear { appDelegate.dockWorthyWindowClosed(windowID) }
    }
}

extension View {
    /// Pairs the open/close halves of `AppDelegate`'s Dock-icon-visibility set, so a new
    /// Dock-worthy window can't add one half and forget the other.
    func dockWorthyWindow(_ appDelegate: AppDelegate) -> some View {
        modifier(DockWorthyWindowModifier(appDelegate: appDelegate))
    }
}
