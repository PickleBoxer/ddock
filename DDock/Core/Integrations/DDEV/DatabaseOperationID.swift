import Foundation

/// Keys `ProjectStore.databaseOperationTracker` per project *and* per action, unlike lifecycle's
/// project-only `OperationTracker<DDEVProject.ID>` - database actions (create/restore/delete a
/// snapshot, export, import, diagnostics) are independent of each other and shouldn't all spin
/// together just because one of them is in flight.
struct DatabaseOperationID: Hashable {
    enum Kind: Hashable {
        case createSnapshot
        case restoreSnapshot(String)
        case deleteSnapshot(String)
        case exportDatabase
        case importDatabase
        case importFiles
        case checkDatabaseMatch
        case volumeDatabaseVersion
    }

    let projectID: DDEVProject.ID
    let kind: Kind
}
