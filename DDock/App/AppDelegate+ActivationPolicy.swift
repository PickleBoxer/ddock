import AppKit

extension AppDelegate {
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
