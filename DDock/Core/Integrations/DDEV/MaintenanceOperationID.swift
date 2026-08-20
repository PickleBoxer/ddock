import Foundation

/// Keys `ProjectStore.maintenanceOperationTracker` per project *and* per action, mirroring
/// `DatabaseOperationID` - toggling Xdebug, toggling XHGui, and deleting a project are independent
/// of each other and shouldn't all spin together just because one of them is in flight.
struct MaintenanceOperationID: Hashable {
    enum Kind: Hashable {
        case toggleXdebug
        case setXHGui(Bool)
        case setShareDefaultProvider(DDEVTerminalCommand.ShareProvider?)
        case delete
    }

    let projectID: DDEVProjectRecord.ID
    let kind: Kind
}
