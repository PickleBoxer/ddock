# DDEV integration

How DDock talks to the `ddev` CLI. Owned by `Core/Services/DDEVService.swift` and
`Core/Models/DDEVProject.swift`. Whether `ddev` itself is installed and reachable is a separate
concern, owned by `Toolchain` — see [startup.md](startup.md).

## Public surface

`DDEVService` is a `final class`, execution-only — it doesn't know whether `ddev` is installed
(that's `Toolchain.status(.ddev)`), only how to run it once resolved. It exposes:

- `fetchProjects() async throws(DDEVServiceError) -> [DDEVProject]` — used by `ListModel`.
- `describe(_ projectName: String) async throws(DDEVServiceError) -> DDEVProjectDetail` — used by
  `ProjectDetailModel`. See [project-detail.md](project-detail.md).
- `perform(_ command: LifecycleCommand, for projectName: String) async throws(DDEVServiceError)` —
  `LifecycleCommand` is `.start`/`.stop`/`.restart`; one entry point for all three lifecycle
  actions, no return value. Exit-code-only: none of these request `-j`/JSON output (see below).
  `ListModel`/`ProjectDetailModel` each keep three public `start()`/`stop()`/`restart()` methods
  that forward to one private `perform(_:)` — this is the seam that collapsed their duplicated
  method bodies.
- `logs(_ projectName: String, service: String, tail: Int) async throws(DDEVServiceError) ->
  String` — one service's log tail as plain text. `ddev logs` has no JSON mode at all, unlike
  every other command here.
- `launchGUIClient(_ command: String, at approot: String) async` — fire-and-forget handoff to a
  `ddev` GUI-database-client subcommand (`sequelace`, `tableplus`, etc., see
  [project-detail.md](project-detail.md)); silently no-ops if `ddev` can't be resolved or the
  handoff fails, matching this action's existing UX.

Callers never see the resolved executable path or how the command is invoked. `AppDelegate`
constructs one `DDEVService` instance inside `Container` and injects it into `ListModel`,
`ProjectDetailModel`, `ProjectLogsModel`, and `DDockApp`'s Scene closures — none of them call
`DDEVService` statically.

## Errors

`DDEVServiceError` has three cases:

- `.notInstalled` — no `ddev` binary found. `ListView` links out to installing DDEV.
- `.invalidOutput(underlying:)` — JSON *decode* failure (folds in whatever `JSONDecoder` throws).
  Only `fetchProjects()`/`describe(_:)` can throw this, since they're the only calls that decode
  JSON, and only once the exit code is already known to be `0` (see Running commands below).
  `ListView` offers a retry.
- `.commandFailed(message:)` — DDEV itself reported a failure (non-zero exit, from any of the
  four commands, or a fatal error before `ddev` could even run the requested one). `message`
  prefers ddev's own structured fatal-log-line `msg` when present (e.g. "Docker error: failed to
  connect to the docker API..."), falling back to raw, ANSI-stripped stderr text otherwise.

`ListModel`/`ProjectDetailModel` store the typed error as-is (`error: DDEVServiceError?`), not
flattened to a `String`.

## Locating the binary

Path resolution is delegated to `ExecutablePathResolver` (`Core/Services/ExecutablePathResolver.swift`).
`Container` builds one instance via `ExecutablePathResolver.ddev()`
(`Core/Services/ExecutablePathResolver+DDEV.swift`) and injects it into both `DDEVService` and
`Toolchain` (see [startup.md](startup.md#detection-model)) — one resolved path, one cache, shared
by both instead of each probing independently. It resolves and caches the path once per run:

1. Checks `/opt/homebrew/bin/ddev`, `/usr/local/bin/ddev`, `/opt/local/bin/ddev` in order.
2. Falls back to `Shell.run("/usr/bin/which", ["ddev"])`.

## Running commands

`fetchProjects()` runs `["list", "-j"]`, `describe(_:)` runs `["describe", projectName, "-j"]` —
both via the shared `Shell.run(_:_:)` (`Core/Services/Shell.swift`), which builds one `Process`
from an executable path + argument array, no shell string interpolation. Both check the exit code
*before* attempting to decode: a fatal error before `ddev` can even run the command (e.g. Docker
unreachable) exits non-zero with empty stdout, so decoding is only attempted on exit `0`; a
non-zero exit throws `.commandFailed` directly (see Errors above) instead of surfacing an opaque
JSON-decode failure on empty output. On success, output decodes into
`DDEVListResponse`/`DDEVDescribeResponse` → `raw`.

`start`/`stop`/`restart` run `["<command>", projectName]`, deliberately **without** `-j` — that
flag's output for these three is an unstructured JSON-lines log stream (one `{"level","msg","time"}`
object per line), not a final structured payload like `list`/`describe` produce, so there's nothing
worth decoding. `logs` runs `["logs", projectName, "-s", service, "--tail", String(tail)]` — `-s`
selects which container's log to show, `--tail` bounds the fetch (DDEV returns the *entire*
buffered log with no `--tail` at all, confirmed empirically - unbounded for a long-running
project). All four decide success or failure purely by `Shell.Output.exitCode` - a non-zero exit
throws `.commandFailed` with stderr's text (ANSI-stripped, or ddev's structured fatal-log message
when present).

## The `DDEVProject` model

Decoded from `ddev list -j`:

```json
{
  "name": "dobrovita",
  "status": "paused",
  "shortroot": "~/dev/code/dobrovita",
  "approot": "/Users/matic/dev/code/dobrovita",
  "primary_url": "https://dobrovita.ddev.site",
  "type": "laravel"
}
```

- `location` maps from `shortroot` (tilde-abbreviated, display-only); `approot` is the full
  absolute path, used to launch external apps — see [open-in.md](open-in.md).
- `status` decodes into `DDEVStatus` (`running`, `paused`, `stopped`, `starting`, `stopping`,
  `unknown`) — falls back to `.unknown` for unrecognized values instead of crashing. `isRunning`
  checks `status == .running`.
- `id` is the project `name` (unique within `ddev list`), not a fresh `UUID()` — keeps row identity
  stable across refreshes, and doubles as the identity value for the Project Detail `WindowGroup`
  (see [architecture.md](architecture.md#entry-point-and-app-shell)).
- `DDEVListResponse` only reads `raw`; the envelope's `level`/`msg`/`time` are dropped.

The richer per-project model, `DDEVProjectDetail` (decoded from `ddev describe`), is a separate
file (`Core/Models/DDEVProjectDetail.swift`) — detail: [project-detail.md](project-detail.md).

## Concurrency

`DDEVService` and the `DDEV*` model types are `Sendable`. In practice, `DDEVService` runs
`@MainActor`-isolated by this project's default (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`),
since `DDEVListResponse`/`DDEVDescribeResponse`'s `Decodable` conformance is itself main-actor-
isolated under this project's `InferIsolatedConformances` setting, and only a main-actor caller
can use it. Acceptable given `fetchProjects()`/`describe(_:)` are typically fast.

**`start`/`stop`/`restart`/`logs` don't stay on the main actor.** Their warm-case latency (~20-28s
for `start`/`restart`, empirically measured) would otherwise freeze the entire app, not just the
calling view. They call through the shared `Shell.run(_:_:)`, which is `@concurrent` -
`nonisolated` alone is not enough for this: this project sets `SWIFT_APPROACHABLE_CONCURRENCY =
YES`, which enables the `NonisolatedNonsendingByDefault` upcoming feature - under it, a plain
`nonisolated async` function defaults to running on the *caller's* actor (here, `@MainActor`,
since every caller lives there), so without `@concurrent` this would still block the main actor
for the full duration. Confirmed both by a standalone compiler-flag-matched spike and by
reproducing the freeze live in the debug build - see
[`.scratch/ddev-nonblocking-actions/spec.md`](../.scratch/ddev-nonblocking-actions/spec.md).
`@concurrent` is safe here specifically because `Shell.run` itself never decodes JSON - the same
obstacle that keeps `fetchProjects()`/`describe(_:)`'s *decoding* step on the main actor doesn't
apply to running the process itself, which is why `Shell.run` is `@concurrent` unconditionally for
every caller, `fetchProjects()`/`describe(_:)` included (they just resume on the main actor after
the `await` and decode there).

Each project's in-flight `start`/`stop`/`restart` and its own error are tracked by
`OperationTracker<ID>` (`Core/Services/OperationTracker.swift`), shared by `ListModel` and
`ProjectDetailModel` - see [architecture.md](architecture.md#concurrency).

## App Sandbox must stay disabled

Under App Sandbox, `Process` cannot launch an external binary — DDEV detection fails entirely.
Don't re-enable it in Signing & Capabilities. `Toolchain` (see [startup.md](startup.md)) shells out
the same way — same constraint applies project-wide.
