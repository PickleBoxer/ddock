import SwiftUI

extension View {
    /// Pairs the open/close halves of `AppDelegate`'s Dock-icon-visibility counter, so a new
    /// Dock-worthy window can't add one half and forget the other.
    func dockWorthyWindow(_ appDelegate: AppDelegate) -> some View {
        onAppear { appDelegate.dockWorthyWindowOpened() }
            .onDisappear { appDelegate.dockWorthyWindowClosed() }
    }
}
