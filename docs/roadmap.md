# Roadmap / Vision

This is the long-term direction for DDock, as sketched by the project owner. **Almost none of it is
built yet** — today's DDock is only the DDEV project list, Settings, and About (see
[architecture.md](architecture.md), [ddev.md](ddev.md), [list.md](list.md)). This document exists
so future work has a scaffold to grow into, without creating folders, services, or abstractions for
features that don't exist yet.

Each section below is the original idea, followed by a **Review** callout where something is
inaccurate, in tension with another part of the vision, or worth a decision before building it —
that was asked for explicitly, since some of this was written without checking current Swift 6 /
SwiftUI practice.

## Overview

DDock is a lightweight, native macOS application for visually managing local DDEV development
environments. It provides a modern macOS interface for discovering, managing, and monitoring DDEV
projects without replacing the CLI. DDock acts as a visual layer on top of DDEV, Docker, and
Homebrew while remaining fast, minimal, and fully native.

## Goals

- Native macOS experience
- Instant startup and low memory usage
- Minimal dependencies
- Modern Swift architecture
- Extensible feature-based design
- Seamless integration with DDEV and Docker
- Developer-first workflow

## Technology Stack

- Swift 6 — accurate, already in place (`SWIFT_VERSION = 6.0`, full language mode).
- SwiftUI — accurate, already the only UI framework in use.
- Observation (`@Observable`) — accurate, already used (`ListModel`).
- Async/await — accurate, already used throughout.
- Foundation — accurate.
- Process API — accurate; see [ddev.md](ddev.md) for the pattern already established
  (`Process.executableURL` + argument array, no shell).
- OSLog — **not yet adopted.** There's no logging anywhere in the app today. Fine as a stated
  direction; adopt it in place of `print` when there's something worth logging (there isn't yet, at
  this size).
- Swift Package Manager ("when the project grows") — accurate framing; the project is a plain
  Xcode project today, no SPM. Modularizing `Core`/`Features` into local packages is a reasonable
  path once there are enough of them to benefit from separate compilation units — not before.

> **Review — resolved:** Swift 6 added **typed throws**
> (`func f() throws(SpecificError) -> T`, via
> [SE-0413](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0413-typed-throws.md)).
> `DDEVService.fetchProjects()` now uses it: `async throws(DDEVServiceError) -> [DDEVProject]`, with
> `DDEVServiceError.invalidOutput(underlying:)` folding in whatever `JSONDecoder` or `Process`
> throws, instead of leaving those as a separate untyped path. `ListModel` catches the typed error
> directly (no cast needed) and `ListView` switches on it exhaustively — `.notInstalled` links out
> to installing DDEV, `.invalidOutput` offers a generic retry. See [ddev.md](ddev.md) for the error
> shape. The underlying rule (typed throws only for small, exhaustively-handled errors; plain
> `throws` otherwise) is now the project-wide standard in `AGENTS.md`, not specific to this service.

## Design Principles

- SwiftUI-first
- AppKit only when a macOS feature requires it — accurate; DDock has zero AppKit today.
- Native controls and interactions
- Feature-first architecture — accurate, matches `Features/`.
- MVVM
- Value-oriented design (struct by default) — accurate; `DDEVProject` is a struct.
- Dependency injection through initializers
- No unnecessary abstractions
- No Storyboards / No Interface Builder — moot for SwiftUI, harmless to state.

> **Review — resolved, MVVM replaced with MV:** Apple's own move from `ObservableObject`/`@Published`
> to `@Observable` removed the main reason MVVM's one-ViewModel-per-View convention existed
> (precise dependency tracking instead of coarse `@Published` invalidation) — argued widely now,
> e.g. Thomas Ricouard's ["SwiftUI in 2025: Forget MVVM"](https://dimillian.medium.com/swiftui-in-2025-forget-mvvm-262ff2bbd2ed)
> and Azam Sharp's ["MV Pattern"](https://betterprogramming.pub/swiftui-architecture-a-complete-guide-to-mv-pattern-approach-5f411eaaaf9e).
> DDock's decision: a feature's `@Observable` class *is* the state (UI state + orchestration), not a
> `ViewModel` mirroring a separate domain model — `ListModel` already works this way, and nothing in
> the codebase is named `ViewModel`. Documented as the standard in
> [AGENTS.md](../AGENTS.md#architecture): name these types `<Feature>Model`, never
> `<Feature>ViewModel`; trivial views need no `@Observable` type at all.
>
> **Review — DI through initializers, not yet followed:** `ListView` currently constructs
> `ListModel()` inline (see [architecture.md](architecture.md)), no injection. Fine at one
> feature; worth adopting once there's a second service/feature pair that actually needs a shared
> instance or a fake for testing — don't wire a container for its own sake before that's true.
>
> **Review — direct contradiction, flagged not resolved:** "No unnecessary abstractions" sits right
> above `AppEnvironment` / `WindowRegistry` / `DependencyContainer` in **Project Structure** below —
> three separate composition-root concepts for an app that has one feature needing state. The
> reference repo this whole restructure was modeled on, Tinycast — a much larger, shipped app — uses
> exactly **one** composition root (`AppCore.shared`), not three. Recommend collapsing to one simple
> container if/when DDock actually needs one, rather than scaffolding three now.

## Architecture

```
SwiftUI View
    │
    ▼
ViewModel
    │
    ▼
Service
    │
    ▼
ProcessRunner
    │
    ▼
ddev / docker / brew
```

> **Review:** the diagram's "ViewModel" label is the resolved MV-vs-MVVM item from Design
> Principles above — read it as `Model` (e.g. `ListModel`). Otherwise matches today's shape
> (`ListView` → `ListModel` → `DDEVService`), except there's no separate `ProcessRunner` layer yet —
> `DDEVService`'s private `run(_:_:)` plays that role
> internally. Extracting it into a shared type is worth doing **once a second service** (Docker,
> Homebrew) needs to shell out too, so the `Process`/`Pipe` boilerplate isn't duplicated three times
> — not before, since a shared abstraction with exactly one caller is premature.

## Project Structure (future)

```
DDock
│
├── App
├── Core
├── Features
├── Shared
├── Resources
└── Tests
```

### App

Application entry point and composition: `App`, `AppState`, `AppEnvironment`, `WindowRegistry`,
`DependencyContainer`.

> **Review:** see the composition-root note above — this is likely more structure than the app
> needs until it's carrying real weight across several features.

### Core

Shared infrastructure: `Models`, `Services`, `Process`, `Configuration`, `Logging`, `Errors`,
`Utilities`, `Extensions`. Matches today's `Core/Models` + `Core/Services`; the rest grow in as
they're actually needed.

### Features

Independent application features, each owning its own Views, Models, and Components (not
`ViewModels` — see the resolved MV/MVVM review under Design Principles above):

- Onboarding
- Dashboard
- Projects (today's `List` is this feature's seed — see [list.md](list.md))
- Containers
- Logs
- Terminal
- Settings (exists)
- About (exists)

### Shared

Reusable UI: `Components`, `Styles`, `Modifiers`, `Assets`.

> **Review — tension with an already-agreed rule:** [architecture.md](architecture.md#when-to-add-shared)
> deliberately keeps `Shared/` **absent** until something genuinely generic needs it, rather than
> pre-scaffolding empty categories. That rule stands — don't create `Shared/Components`,
> `Shared/Styles`, etc. speculatively; add them the day a second feature actually needs to share a
> concrete piece of UI.

### Resources / Tests

Not present today (no XCTest target). Add `Tests` when there's logic worth covering beyond what a
type checker already verifies.

## Core Services (future)

`ProcessRunner`, `DdevService` (exists as `DDEVService`), `DockerService`, `HomebrewService`,
`ProjectDiscoveryService`, `SettingsService`, `UpdateService`.

> **Review:** if/when `DockerService` and `HomebrewService` are built, they need the **same App
> Sandbox constraint** already discovered and documented for `DDEVService` — see
> [ddev.md](ddev.md#app-sandbox-must-stay-disabled). This is a project-wide setting, not something
> to re-litigate per service.

## Startup Flow (future)

```
Launch
  → DependencyContainer
  → Load Settings
  → Detect Homebrew
  → Detect Docker
  → Detect DDEV
  → Run Onboarding (if needed)
  → Scan Projects
  → Dashboard
```

## Onboarding (future)

DDock automatically verifies the local development environment: detect Homebrew, detect Docker
Desktop, detect DDEV, install missing dependencies with user approval, choose a project directory,
discover existing DDEV projects, open Dashboard.

## Main Features (future)

- Discover DDEV projects automatically (exists — see [list.md](list.md))
- Start, stop and restart projects
- View project status (exists, partially — running/stopped/paused; see [ddev.md](ddev.md))
- View Docker containers
- Stream logs
- Open project in Finder
- Open project in Terminal
- Open project in preferred editor
- Global search
- Native notifications
- Menu Bar integration (exists)
- Multiple native windows (exists — Settings, List, About are already separate windows)

## macOS Integration (future)

- Native SwiftUI windows (exists)
- Sidebar navigation
- Toolbar
- Context menus
- Menu Bar application (exists)
- Notifications
- Finder integration
- Dock menu
- Multiple windows (exists)

> **Review — real conflict, needs a decision before Dashboard/multi-window work starts:** a "Dock
> menu" requires the app to show a Dock icon, i.e. a regular (non-accessory) app. Today DDock is
> `MenuBarExtra`-only with no Dock icon (an accessory app, `LSUIElement`-style) — that's what "Menu
> Bar integration" a few lines up already describes. Both can't be true at once as currently built.
> This needs an explicit choice before Dashboard/sidebar/toolbar work begins: stay a menu-bar-only
> accessory (no Dock icon, ever), or become a regular Dock app with the menu bar extra as a
> secondary entry point (the Docker Desktop / Rectangle Pro shape). Not resolved here — it's a
> product decision, not a docs fix.

## Performance

DDock prioritizes responsiveness: lazy loading, async operations, background process execution,
minimal global state, efficient caching, no polling unless necessary, small binary size, low memory
usage.

## Coding Standards

- Swift API Design Guidelines
- Apple Human Interface Guidelines
- SwiftLint
- Strict Swift Concurrency
- struct by default
- final class when reference semantics are required
- @Observable instead of ObservableObject
- Typed errors
- Async/await
- OSLog instead of print
- One responsibility per type
- Small composable SwiftUI views
- Business logic contained within services
- Views remain declarative and free of business logic

> **Review:**
> - **SwiftLint** is a real added dependency (a tool + build phase), which sits in mild tension with
>   "Minimal dependencies" under Goals above. Not wrong to want it, just worth being deliberate: add
>   it when the codebase is big enough that style drift is an actual problem, not by default.
> - **"Strict Swift Concurrency"** — the accurate term for what's actually configured today is
>   **Swift 6 language mode** (`SWIFT_VERSION = 6.0`), which is the full, non-optional set of
>   data-race checks. "Strict Concurrency Checking" was the name of the older Swift 5 opt-in flag
>   (`SWIFT_STRICT_CONCURRENCY = complete`) that Swift 6 mode supersedes — worth using the current
>   term going forward so it's clear which mechanism is meant.
> - Everything else in this list is already followed by the current code (`struct` domain models,
>   `final class` for `ListModel`, `@Observable`, `async`/`await`, declarative views with logic
>   pushed into `DDEVService`/`ListModel`) or is a reasonable, uncontroversial direction (OSLog,
>   typed errors — see the Technology Stack review above).

## Vision

DDock should feel like a first-party macOS developer tool — fast, elegant, and unobtrusive. It
should complement the DDEV CLI rather than replace it, providing developers with a native visual
interface that integrates naturally into the macOS ecosystem while remaining extensible for future
capabilities.
