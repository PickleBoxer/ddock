# Architecture

How DDock is wired together. See the per-subsystem docs for internals:
[DDEV integration](ddev.md) · [project list](list.md). Long-term direction, not yet built, lives in
[the roadmap](roadmap.md).

## Entry point and scenes

`DDockApp` (`App/DDockApp.swift`, `@main`) declares three scenes:

- **`MenuBarExtra`** — the persistent menu-bar item; its menu opens the other two scenes and quits
  the app. The app has no Dock icon and doesn't appear in Cmd+Tab (`INFOPLIST_KEY_LSUIElement =
  YES`) — required for a menu-bar-only app; `MenuBarExtra` alone doesn't suppress the Dock icon.
  Each "open a window" menu button follows `openWindow(id:)` with `NSApp.activate()`, the macOS
  14+ replacement for the deprecated `activate(ignoringOtherApps:)`. `Window` scenes are
  single-instance by `id`, so `openWindow` brings an already-open window forward; `activate()`
  brings the app itself forward, which accessory apps don't do automatically when a window opens.
- **`Settings`** — the native macOS Settings window, backed by `Features/Settings/SettingsView`:
  shows whether DDEV is installed ([ddev.md](ddev.md)) and a "Launch at login" toggle backed by
  `Features/Settings/LaunchAtLoginService.swift` (`SMAppService`, macOS 13+'s login-item API —
  reads and sets real system state, not just a stored preference). Not in `Core/` — nothing else
  depends on it.
- **`Window("DDock Project List", id: "project-list-window")`** — backed by
  `Features/List/ListView`. See [list.md](list.md) for the feature itself.
- **`Window("About DDock", id: "about-window")`** — backed by `Features/About/AboutView`,
  `.windowResizability(.contentSize)` so it can't be resized.

There is no AppKit window controller and no dependency container: the app is small enough that
`ListView` constructs its own `ListModel` directly (`@State private var model = ListModel()`)
rather than receiving one injected.

## Core vs. Features boundary

- **`Features/`** owns everything user-facing, grouped by capability rather than by file type. A
  feature folder holds its view(s) and, if it needs state, one `@Observable` model
  (`Features/List/ListModel.swift`) — see [AGENTS.md](../AGENTS.md#architecture) for the state
  ownership rule. Nothing under `Features/` is imported by another feature.
- **`Core/`** owns the things more than one feature would otherwise need to duplicate — today
  that's DDEV discovery and execution (`Core/Services/DDEVService.swift`) and the DDEV domain model
  (`Core/Models/DDEVProject.swift`). Detail: [ddev.md](ddev.md).

### When to add `Shared/`

There's currently no `Shared/` folder — nothing in the app is generic enough to qualify. Add it
back only for code with **no dependency on the DDEV domain or a specific feature** (e.g. a generic
`LoadingView`, a `View`/`Color` extension used for its own sake). If something is only used by two
features, prefer putting it in whichever feature owns the concept, or promoting it to `Core/` if
it's infrastructure — don't create `Shared/` speculatively.

## Concurrency

The target builds in **full Swift 6 language mode** (`SWIFT_VERSION = 6.0`), so data-race safety
violations are hard errors project-wide, plus `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` — every
type is `@MainActor` by default unless it opts out. Subsystem docs note where a type deliberately
crosses that boundary (e.g. `DDEVService` being `Sendable` so it can run `Process` off the view's
actor).
