# One operation lock per project, plus a system-wide lock, replacing four per-kind trackers

Every mutating action against a project (start/stop/restart, snapshot ops, Xdebug/XHGui, delete,
add-on install/remove, per-project config writes) now shares a single lock per project, rather than
today's four independent trackers (lifecycle, database, maintenance, add-ons) that let unrelated
actions on the same project run concurrently. A second mutating action requested while one is
already in flight for that project is rejected outright — never queued — and that rejection is
surfaced to the user as a visible error, not silently dropped, even though the triggering UI
controls are also expected to already be disabled in the common case. A separate system-wide lock
covers actions with no single project as their target (`poweroff`, `clean --all`,
`delete-all-images`, global config writes) and is mutually exclusive with every project lock in
both directions. Read-only fetches never participate in either lock.

## Considered options

- Keep today's four separate per-kind trackers — rejected: allows independent actions on the same
  project to race each other (e.g. an Xdebug toggle and a snapshot restore running concurrently),
  which is exactly what this decision closes off, at the cost of the finer-grained parallelism
  those separate trackers gave.
- Queue a second request instead of rejecting it — rejected in favor of rejecting outright, matching
  the simpler "one thing at a time per project" model without needing to reason about queued-action
  ordering or cancellation.

## Consequences

- `DatabaseOperationID`'s `snapshotThenRestore`/`snapshotThenImportDatabase` cases — and the
  combo-spanning logic in `createSnapshotThenRestore`/`createSnapshotThenImportDatabase` built to
  keep a target row busy across two sequential calls — become unnecessary. The project lock is
  already held across both calls for free; that special-casing should be deleted, not ported
  forward.
- `MaintenanceOperationID`, `AddonOperationID`, and the plain `OperationTracker<DDEVProjectRecord.ID>`
  used for lifecycle collapse into one project-scoped lock type; per-action identity (which
  specific button should show a spinner) is still tracked for UI purposes, but the reject-on-
  conflict check happens at the project level, not the action-kind level.
