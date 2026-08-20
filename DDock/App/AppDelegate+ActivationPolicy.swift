import AppKit

extension AppDelegate {
    func dockWorthyWindowOpened(_ id: UUID) {
        dockWorthyWindowIDs.insert(id)
        NSApp.setActivationPolicy(.regular)
    }

    func dockWorthyWindowClosed(_ id: UUID) {
        dockWorthyWindowIDs.remove(id)
        if dockWorthyWindowIDs.isEmpty {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
