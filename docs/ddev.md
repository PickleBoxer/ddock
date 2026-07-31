# DDEV integration

How DDock talks to the `ddev` CLI. Owned by `Core/Services/DDEVService.swift` and
`Core/Models/DDEVProject.swift`.

## Public surface

`DDEVService` is a `final class` — not a static-enum namespace like it used to be — conforming to
`ToolDetecting` (see [startup.md](startup.md)) so the composition root (`Container`) can hold and
inject a real instance. It exposes:

- `status() async -> ToolStatus` — the `ToolDetecting` conformance, used by `SettingsView` and the
  onboarding wizard. Never exposes the resolved path.
- `fetchProjects() async throws(DDEVServiceError) -> [DDEVProject]` — used by `ListModel`.
- `describe(_ projectName: String) async throws(DDEVServiceError) -> DDEVProjectDetail` — used by
  `ProjectDetailModel`. See [project-detail.md](project-detail.md).
- `start(_ projectName: String)`, `stop(_ projectName: String)`, `restart(_ projectName: String)
  async throws(DDEVServiceError)` — lifecycle actions, no return value. Exit-code-only: none of
  these request `-j`/JSON output (see below).
- `logs(_ projectName: String, service: String, tail: Int) async throws(DDEVServiceError) ->
  String` — one service's log tail as plain text. `ddev logs` has no JSON mode at all, unlike
  every other command here.

Callers never see the resolved executable path or how the command is invoked. `AppDelegate`
constructs one `DDEVService` instance inside `Container` and injects it into `ListModel`,
`ProjectDetailModel` (via `ProjectDetailView`, opened by `AppDelegate.openProjectDetail(_:)` — see
[project-detail.md](project-detail.md)), and `SettingsView` — none of them call `DDEVService`
statically anymore.

## Errors

`DDEVServiceError` has three cases:

- `.notInstalled` — no `ddev` binary found. `ListView` links out to installing DDEV.
- `.invalidOutput(underlying:)` — JSON *decode* failure (folds in whatever `JSONDecoder` or
  `Process`/`Pipe` throws). Only `fetchProjects()`/`describe(_:)` can throw this, since they're
  the only calls that decode JSON. `ListView` offers a retry.
- `.commandFailed(message:)` — DDEV itself reported a failure (non-zero exit); `message` is its
  own stderr text, ANSI-stripped. Thrown by `start`/`stop`/`restart`/`logs`, which never decode
  JSON at all, so a bad exit code is the only failure signal available.

`ListModel`/`ProjectDetailModel` store the typed error as-is (`error: DDEVServiceError?`), not
flattened to a `String`.

## Locating the binary

Path resolution is delegated to `ExecutablePathResolver` (`Core/Services/ExecutablePathResolver.swift`,
shared with `HomebrewService`/`DockerService` — see [startup.md](startup.md#the-three-services)),
which resolves and caches the path once per run:

1. Checks `/opt/homebrew/bin/ddev`, `/usr/local/bin/ddev`, `/opt/local/bin/ddev` in order.
2. Falls back to `/usr/bin/which ddev` via `Process.executableURL` (no shell), with `PATH` seeded.

## Running commands

`fetchProjects()` runs `["list", "-j"]`, `describe(_:)` runs `["describe", projectName, "-j"]` —
both via `Process.executableURL` + an argument array, no shell string interpolation. Output decodes
into `DDEVListResponse`/`DDEVDescribeResponse` → `raw`. These two go through the private
main-actor-isolated `run(_:_:)` helper.

`start`/`stop`/`restart` run `["<command>", projectName]`, deliberately **without** `-j` — that
flag's output for these three is an unstructured JSON-lines log stream (one `{"level","msg","time"}`
object per line), not a final structured payload like `list`/`describe` produce, so there's nothing
worth decoding. `logs` runs `["logs", projectName, "-s", service, "--tail", String(tail)]` — `-s`
selects which container's log to show, `--tail` bounds the fetch (DDEV returns the *entire*
buffered log with no `--tail` at all, confirmed empirically - unbounded for a long-running
project). These four go through a separate `runToCompletion(_:_:)` helper (see Concurrency below):
success or failure is decided purely by `process.terminationStatus` - a non-zero exit throws
`.commandFailed` with stderr's text, ANSI-stripped.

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
  stable across refreshes.
- `DDEVListResponse` only reads `raw`; the envelope's `level`/`msg`/`time` are dropped.

The richer per-project model, `DDEVProjectDetail` (decoded from `ddev describe`), is a separate
file (`Core/Models/DDEVProjectDetail.swift`) — detail: [project-detail.md](project-detail.md).

## Concurrency

`DDEVService` conforms to `ToolDetecting: Sendable` (see [startup.md](startup.md)), and the
`DDEV*` model types are `Sendable` too. In practice, `DDEVService` runs `@MainActor`-isolated by
this project's default (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`) — confirmed empirically: an
explicit `nonisolated`/`actor` was tried and rejected by the compiler, because
`DDEVListResponse`/`DDEVDescribeResponse`'s `Decodable` conformance is itself main-actor-isolated
under this project's `InferIsolatedConformances` setting, and only a main-actor caller can use it.
So `DDEVService.run(_:_:)`'s blocking `Process.run()`/`waitUntilExit()`/`readToEnd()` calls execute
on the main actor, same as `HomebrewService`/`DockerService` — this was already true before
`DDEVService` was a `final class` (previously a static-enum namespace), not a regression
introduced by that change. Acceptable given DDEV/Homebrew/Docker CLI invocations are typically
fast; revisit if that stops being true.

**`start`/`stop`/`restart`/`logs` don't stay on the main actor.** Their warm-case latency (~20-28s
for `start`/`restart`, empirically measured) is exactly the "stops being true" case above -
blocking the main actor that long would freeze the entire app, not just the calling view. Their
shared `runToCompletion(_:_:)` helper is `@concurrent private nonisolated static` - `static` so it
can't accidentally capture `self` and re-introduce isolation, `@concurrent` so it actually runs on
the concurrent thread pool. `nonisolated` alone is not enough for this: this project sets
`SWIFT_APPROACHABLE_CONCURRENCY = YES`, which enables the `NonisolatedNonsendingByDefault`
upcoming feature - under it, a plain `nonisolated async` function defaults to running on the
*caller's* actor (here, `@MainActor`, since every caller lives there), so without `@concurrent`
this would still block the main actor for the full duration. Confirmed both by a standalone
compiler-flag-matched spike and by reproducing the freeze live in the debug build - see
[`.scratch/ddev-nonblocking-actions/spec.md`](../.scratch/ddev-nonblocking-actions/spec.md).
`@concurrent` is safe here specifically because these four calls never touch a
main-actor-isolated `Decodable` type (they don't decode JSON at all, unlike `run(_:_:)` above) -
the same obstacle that blocked going off-actor for `fetchProjects()`/`describe(_:)` doesn't apply
here.

Each project's in-flight `start`/`stop`/`restart` and its own error are tracked by
`OperationTracker<ID>` (`Core/Services/OperationTracker.swift`), shared by `ListModel` and
`ProjectDetailModel` - see [architecture.md](architecture.md#concurrency).

## App Sandbox must stay disabled

Under App Sandbox, `Process` cannot launch an external binary — DDEV detection fails entirely.
Don't re-enable it in Signing & Capabilities. `HomebrewService`/`DockerService` (see
[startup.md](startup.md)) shell out the same way — same constraint applies project-wide.
