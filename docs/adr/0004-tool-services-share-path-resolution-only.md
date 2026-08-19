# Tool services share path resolution, not command execution

`Docker`, `Homebrew`, and `DDEV` each hold their own private `ExecutablePathResolver` instance
and their own private run methods (e.g. `DDEV`'s `runDDEV`/`runCommand`/`runDiagnostic`). Only
the path-resolution logic is shared between them, via `ExecutablePathResolver`; command
execution deliberately stays per-service and unshared.

## Why

Each tool's commands differ enough in shape (flags, output parsing, error handling) that a
shared execution layer would need to abstract over those differences rather than remove
duplication — the only genuinely identical piece of logic across all three is "find the
binary."
