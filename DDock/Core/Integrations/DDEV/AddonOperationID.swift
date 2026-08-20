import Foundation

/// Keys `AddonStore`'s operation tracker per project *and* per add-on source - no `Kind`, since only
/// one action (install/update/remove) can sensibly be in flight against a given `(project, addon)`
/// pair at once. Superseded by `ProjectOperationLock` (ADR-0011) starting ticket 05, alongside the
/// rest of `AddonStore`'s wiring.
struct AddonOperationID: Hashable {
    let projectID: DDEVProjectRecord.ID
    let source: String
}
