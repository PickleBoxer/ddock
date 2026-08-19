# Terminal handoff opens documents, never runs AppleScript

Every "run this in a terminal" action (editing `ddev config`, `ddev share`, `ddev ssh`,
diagnostics) needs to hand a command to whichever terminal app the user has. DDock never
requests the Automation permission (`NSAppleEventsUsageDescription`) or uses `NSAppleScript`/
`do script` to do this. Instead, each action writes a temporary script/config file and opens it
via `NSWorkspace`, relying on each terminal's own document-type handling (Terminal.app and
Ghostty share one document type; Warp uses a Launch Configuration + URL scheme). `do script`
was rejected because it only covers Terminal.app/iTerm2 and would reintroduce a permission
prompt this codebase deliberately removed.

## Consequences

Each newly-supported terminal needs its own document-format handling, but no user ever sees an
Automation permission dialog.
