# Architecture

How DDock is wired together.

## Entry point and scenes

`DDockApp` (`App/DDockApp.swift`, `@main`) declares three scenes:

- **`MenuBarExtra`** — the persistent menu-bar item; its menu opens the other two scenes and quits
  the app.
- **`Settings`** — the native macOS Settings window, backed by `Features/Settings/SettingsView`.
- **`Window("DDock Project List", id: "project-list-window")`** — backed by
  `Features/List/ListView`.
- **`Window("About DDock", id: "about-window")`** — backed by `Features/About/AboutView`,
  `.windowResizability(.contentSize)` so it can't be resized.

There is no AppKit window controller and no dependency container: the app is small enough that
`ListView` constructs its own `ListModel` directly (`@State private var model = ListModel()`)
rather than receiving one injected.

## Core vs. Features boundary

- **`Features/`** owns everything user-facing, grouped by capability rather than by file type. A
  feature folder holds its view(s) and, if it needs one, its own `@Observable` view model
  (`Features/List/ListModel.swift`). Nothing under `Features/` is imported by another feature.
- **`Core/`** owns the things more than one feature would otherwise need to duplicate:
  - `Core/Services/DDEVService.swift` — locates the `ddev` binary (checking common Homebrew/
    MacPorts install paths before falling back to `which ddev`) and runs DDEV commands
    asynchronously. Exposes only `isInstalled()` (used by `Settings`, which never needs the actual
    path) and `fetchProjects()` (used by `List`) — callers never see the resolved executable path or
    how the command is invoked.
  - `Core/Models/DDEVProject.swift` — the domain model decoded from `ddev list -j`'s JSON output
    (`DDEVProject`, `DDEVStatus`, and the top-level `DDEVListResponse` wrapper). Used by `List`'s
    view and model.

### When to add `Shared/`

There's currently no `Shared/` folder — nothing in the app is generic enough to qualify. Add it
back only for code with **no dependency on the DDEV domain or a specific feature** (e.g. a generic
`LoadingView`, a `View`/`Color` extension used for its own sake). If something is only used by two
features, prefer putting it in whichever feature owns the concept, or promoting it to `Core/` if
it's infrastructure — don't create `Shared/` speculatively.

## Concurrency

The target builds in **full Swift 6 language mode** (`SWIFT_VERSION = 6.0`), so data-race safety
violations are hard errors project-wide, plus `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`.
Practically:

- Everything is `@MainActor` by default; `ListModel` and `AboutView`/`SettingsView` rely on this
  implicit isolation rather than declaring it themselves.
- `DDEVService` and the `DDEV*` model types are explicitly `Sendable` so they can cross into the
  `Process`-based execution code without being pinned to the main actor.
- `DDEVService.run(_:_:)` shells out via `Process` + `Pipe`, reading the pipe with `readToEnd()`
  inside an `async` function — this keeps the blocking I/O off whatever calls it, but `Process`
  itself still runs synchronously once launched.

## DDEV integration flow

1. `ListModel.fetchProjects()` calls `DDEVService.fetchProjects()`; `SettingsView`'s `.task` calls
   `DDEVService.isInstalled()`. Neither caller knows how DDEV is located or invoked.
2. `DDEVService` resolves and caches the `ddev` executable path once per run: checks
   `/opt/homebrew/bin/ddev`, `/usr/local/bin/ddev`, `/opt/local/bin/ddev` in order, then falls back
   to running `/usr/bin/which ddev` directly (no shell) with `PATH` seeded so it resolves even
   outside a login shell.
3. `fetchProjects()` runs the resolved binary with `["list", "-j"]` (direct `Process.executableURL`
   + argument array — no shell string interpolation) and decodes the output into
   `DDEVListResponse`, returning its `raw` array of `DDEVProject`.
4. Each `status` string decodes into the `DDEVStatus` enum, falling back to `.unknown` for values
   DDEV might add later rather than crashing the decode. `isRunning` checks `status == .running`
   instead of matching against raw strings. Errors (DDEV not installed, decode failure) are thrown
   and surfaced by `ListModel` as `errorMessage`; `ListView` renders that as an inline retry state.

**App Sandbox stays disabled.** The target originally had `ENABLE_APP_SANDBOX = YES` (an Xcode
template default); under App Sandbox, `Process` cannot launch an external binary like `ddev` at
all, so every project fetch failed with "DDEV could not be found" even when it was installed and on
`PATH`. Sandboxing a tool whose entire job is shelling out to a locally-installed developer CLI is a
contradiction, so the capability was removed rather than worked around.
