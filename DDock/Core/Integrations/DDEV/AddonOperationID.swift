import Foundation

/// Keys `AddonStore`'s operation tracker per project *and* per add-on source. No `Kind`, unlike
/// `DatabaseOperationID`/`MaintenanceOperationID` - only one action (install/update/remove) can
/// sensibly be in flight against a given `(project, addon)` pair at once.
struct AddonOperationID: Hashable {
    let projectID: DDEVProjectRecord.ID
    let source: String
}
