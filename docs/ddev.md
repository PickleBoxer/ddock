# DDEV integration

How DDock talks to the `ddev` CLI. Owned by `Core/Services/DDEVService.swift` and
`Core/Models/DDEVProject.swift`.

## Public surface

`DDEVService` exposes three functions:

- `isInstalled() async -> Bool` — used by `SettingsView`. Never exposes the resolved path.
- `fetchProjects() async throws(DDEVServiceError) -> [DDEVProject]` — used by `ListModel`.
- `describe(_ projectName: String) async throws(DDEVServiceError) -> DDEVProjectDetail` — used by
  `ProjectDetailModel`. See [project-detail.md](project-detail.md).

Callers never see the resolved executable path or how the command is invoked.

## Errors

`fetchProjects()` uses typed throws — `DDEVServiceError` has two cases, and callers branch on both:

- `.notInstalled` — no `ddev` binary found. `ListView` links out to installing DDEV.
- `.invalidOutput(underlying:)` — output couldn't be parsed (folds in whatever `JSONDecoder` or
  `Process`/`Pipe` throws). `ListView` offers a retry.

`ListModel` stores the typed error as-is (`error: DDEVServiceError?`), not flattened to a `String`.

## Locating the binary

`resolveExecutablePath()` resolves and caches the path once per run:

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

`DDEVService` and the `DDEV*` model types are `Sendable`. `DDEVService.run(_:_:)` reads the pipe
with `readToEnd()` inside an `async` function.

## App Sandbox must stay disabled

Under App Sandbox, `Process` cannot launch an external binary — DDEV detection fails entirely.
Don't re-enable it in Signing & Capabilities. If `DockerService`/`HomebrewService` are added (see
[roadmap.md](roadmap.md)), same constraint applies project-wide.
