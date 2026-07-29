# DDEV integration

How DDock talks to the `ddev` CLI. Owned by `Core/Services/DDEVService.swift` and
`Core/Models/DDEVProject.swift`.

## Public surface

`DDEVService` exposes exactly two functions — nothing else:

- `isInstalled() async -> Bool` — used by `SettingsView` to show an installed/not-found indicator.
  It never needs the resolved path, so it never sees one.
- `fetchProjects() async throws(DDEVServiceError) -> [DDEVProject]` — used by `ListModel`.

Callers never see the resolved executable path or how the command is invoked; that's entirely
`DDEVService`'s concern. This is deliberate: it's the reason a UI bug (see below) was fixable
without touching either caller.

## Errors

`fetchProjects()` uses [typed throws](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0413-typed-throws.md)
rather than plain `throws`, because callers here genuinely do handle it exhaustively —
`DDEVServiceError` has exactly two cases, and `ListView` shows a different action for each:

- `.notInstalled` — no `ddev` binary found. `ListView` links out to installing DDEV instead of
  offering a retry, since retrying without DDEV installed can't succeed.
- `.invalidOutput(underlying:)` — the command ran but its output couldn't be parsed. Folds in
  whatever `JSONDecoder` or `Process`/`Pipe` throws, so `fetchProjects()` only ever throws one type;
  `ListView` offers a generic retry here.

`ListModel` catches the typed error directly with no cast, and stores it as-is (`error:
DDEVServiceError?`) rather than flattening it to a `String` — that's what lets `ListView` switch on
the case instead of just displaying a message.

## Locating the binary

`resolveExecutablePath()` resolves and caches the `ddev` path once per run:

1. Checks `/opt/homebrew/bin/ddev`, `/usr/local/bin/ddev`, `/opt/local/bin/ddev` in order (Apple
   Silicon Homebrew, Intel Homebrew/manual install, MacPorts).
2. Falls back to running `/usr/bin/which ddev` directly — via `Process.executableURL`, not a shell
   — with `PATH` seeded so it resolves even outside a login shell.

## Running commands

`fetchProjects()` runs the resolved binary with `["list", "-j"]` via `Process.executableURL` +
an argument array — no `/bin/zsh -c` string interpolation, so there's no shell parsing a
constructed command string. The output is decoded into `DDEVListResponse`, returning its `raw`
array of `DDEVProject`.

## The `DDEVProject` model

Decoded from `ddev list -j`'s JSON. Confirmed against real output (`ddev list -j | jq .`) rather
than assumed — the original model was missing a field and using an untyped status:

```json
{
  "name": "dobrovita",
  "status": "paused",
  "shortroot": "~/dev/code/dobrovita",
  "primary_url": "https://dobrovita.ddev.site",
  "type": "laravel"
}
```

- `location` maps from `shortroot` — the original model dropped this entirely, even though it's
  one of the four columns DDEV's own CLI table shows.
- `status` decodes into the `DDEVStatus` enum (`running`, `paused`, `stopped`, `starting`,
  `stopping`, `unknown`) instead of a raw `String`. Decoding falls back to `.unknown` for values
  DDEV might add later rather than crashing. `isRunning` checks `status == .running` — the original
  code's `status.lowercased().contains("ok")` check was dead logic that never matched anything DDEV
  actually returns.
- `id` is the project `name`, not a fresh `UUID()` — names are unique within `ddev list`, and a
  stable id lets SwiftUI preserve row identity across refreshes instead of tearing down and
  rebuilding every row on each fetch.
- The envelope's `level`/`msg`/`time` fields are dropped from `DDEVListResponse` — only `raw` was
  ever read.

## Concurrency

`DDEVService` and the `DDEV*` model types are `Sendable` so they can cross into `Process`-based
execution without being pinned to the main actor. `DDEVService.run(_:_:)` reads the pipe with
`readToEnd()` inside an `async` function, keeping the blocking I/O off whatever calls it — though
`Process` itself still runs synchronously once launched.

## App Sandbox must stay disabled

The target originally had `ENABLE_APP_SANDBOX = YES` (an Xcode template default). Under App
Sandbox, `Process` cannot launch an external binary like `ddev` at all — every project fetch failed
with "DDEV could not be found" even when it was installed and on `PATH`. Confirmed via
`codesign -d --entitlements` on the built `.app` (`com.apple.security.app-sandbox` was present) and
by running the same `DDEVService` code unsandboxed, where it worked correctly.

Sandboxing a tool whose entire job is shelling out to a locally-installed developer CLI is a
contradiction, so the capability was removed rather than worked around. Don't re-enable it in
Signing & Capabilities — and if `DockerService`/`HomebrewService` are ever added (see
[roadmap.md](roadmap.md)), they need the same treatment: any service that shells out needs the
sandbox off, project-wide, not per-service.
