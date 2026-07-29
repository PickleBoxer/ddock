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
  - `Core/Services/ShellService.swift` — locates the `ddev` binary (checking common Homebrew/
    MacPorts install paths before falling back to `which ddev` via `/bin/zsh`) and runs DDEV CLI
    commands asynchronously. Used by both `List` (to fetch the project list) and `Settings` (to
    display the detected DDEV path).
  - `Core/Models/DDEVProject.swift` — the domain model decoded from `ddev list -j`'s JSON output
    (`DDEVProject`, and the top-level `DDEVListResponse` wrapper). Used by `List`'s view and model.

### When to add `Shared/`

There's currently no `Shared/` folder — nothing in the app is generic enough to qualify. Add it
back only for code with **no dependency on the DDEV domain or a specific feature** (e.g. a generic
`LoadingView`, a `View`/`Color` extension used for its own sake). If something is only used by two
features, prefer putting it in whichever feature owns the concept, or promoting it to `Core/` if
it's infrastructure — don't create `Shared/` speculatively.

## Concurrency

The target builds with `SWIFT_VERSION = 5.0` but `SWIFT_APPROACHABLE_CONCURRENCY = YES` and
`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` — Xcode 26's opt-in on-ramp, **not** full Swift 6
language mode (that would be `SWIFT_VERSION = 6.0`, catching data-race violations as hard errors
project-wide). Practically:

- Everything is `@MainActor` by default; `ListModel` and `AboutView`/`SettingsView` rely on this
  implicit isolation rather than declaring it themselves.
- `ShellService` and the `DDEV*` model types are explicitly `Sendable` structs so they can cross
  into the `Process`/shell-execution code without being pinned to the main actor.
- `ShellService.runRawCommand` shells out via `Process` + `Pipe`, reading the pipe with
  `readToEnd()` inside an `async` function — this keeps the blocking I/O off whatever calls it, but
  `Process` itself still runs synchronously once launched.

Moving to full Swift 6 language mode (`SWIFT_VERSION = 6.0`) is a reasonable follow-up once the app
grows, but is a project-wide toolchain change and out of scope for a folder restructure — flagged
here rather than done silently.

## DDEV integration flow

1. `ListModel.fetchProjects()` (or `SettingsView`'s `.task`) calls into `ShellService`.
2. `ShellService.findDDEVPath()` checks `/opt/homebrew/bin/ddev`, `/usr/local/bin/ddev`,
   `/opt/local/bin/ddev` in order before falling back to `which ddev`.
3. `ShellService.runDDEVCommand(_:)` runs the resolved binary with the given arguments (e.g.
   `"list -j"`) via `/bin/zsh -c`, with `PATH` seeded so `which` resolves correctly even outside a
   login shell.
4. The raw JSON string is decoded into `DDEVListResponse`, whose `raw` array of `DDEVProject` feeds
   `ListModel.projects`. Decoding failures are surfaced as `errorMessage` rather than thrown further
   up — `ListView` renders that as an inline retry state.
