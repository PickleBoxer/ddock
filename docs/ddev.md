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

Callers never see the resolved executable path or how the command is invoked. `AppDelegate`
constructs one `DDEVService` instance inside `Container` and injects it into `ListModel`,
`ProjectDetailModel` (via `ProjectDetailView`, opened by `AppDelegate.openProjectDetail(_:)` — see
[project-detail.md](project-detail.md)), and `SettingsView` — none of them call `DDEVService`
statically anymore.

## Errors

`fetchProjects()` uses typed throws — `DDEVServiceError` has two cases, and callers branch on both:

- `.notInstalled` — no `ddev` binary found. `ListView` links out to installing DDEV.
- `.invalidOutput(underlying:)` — output couldn't be parsed (folds in whatever `JSONDecoder` or
  `Process`/`Pipe` throws). `ListView` offers a retry.

`ListModel` stores the typed error as-is (`error: DDEVServiceError?`), not flattened to a `String`.

## Locating the binary

Path resolution is delegated to `ExecutablePathResolver` (`Core/Services/ExecutablePathResolver.swift`,
shared with `HomebrewService`/`DockerService` — see [startup.md](startup.md#the-three-services)),
which resolves and caches the path once per run:

1. Checks `/opt/homebrew/bin/ddev`, `/usr/local/bin/ddev`, `/opt/local/bin/ddev` in order.
2. Falls back to `/usr/bin/which ddev` via `Process.executableURL` (no shell), with `PATH` seeded.

## Running commands

`fetchProjects()` runs `["list", "-j"]`, `describe(_:)` runs `["describe", projectName, "-j"]` —
both via `Process.executableURL` + an argument array, no shell string interpolation. Output decodes
into `DDEVListResponse`/`DDEVDescribeResponse` → `raw`.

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

## App Sandbox must stay disabled

Under App Sandbox, `Process` cannot launch an external binary — DDEV detection fails entirely.
Don't re-enable it in Signing & Capabilities. `HomebrewService`/`DockerService` (see
[startup.md](startup.md)) shell out the same way — same constraint applies project-wide.
