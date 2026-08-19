# Destructive database operations use one confirmation dialog, never typed-name confirmation

Restore, import-db, import-files, and delete-snapshot all use a single `.confirmationDialog`
with a destructive-role button and explicit "cannot be undone" copy — no typed-name
confirmation gate, one consistent friction level across all four.

## Why

Keeps destructive-action UX uniform across the database-management feature rather than
escalating friction per action; a future reader used to typed-name confirmation elsewhere would
otherwise reasonably wonder why it's missing here.
