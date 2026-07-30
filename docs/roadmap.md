# Roadmap / Vision

Long-term direction, as sketched by the project owner. **Almost none of it is built yet** — today's
DDock is only the DDEV project list, Settings, and About (see [architecture.md](architecture.md),
[ddev.md](ddev.md), [list.md](list.md)). Don't create folders, services, or abstractions for
features that don't exist yet.

Each section is the original idea, followed by a **Review** callout for anything inaccurate, in
tension with another part of the vision, or worth a decision before building it.

## Overview

DDock is a lightweight, native macOS application for visually managing local DDEV development
environments — a visual layer on top of DDEV, Docker, and Homebrew, fast, minimal, fully native.

## Goals

- Native macOS experience
- Instant startup and low memory usage
- Minimal dependencies
- Modern Swift architecture
- Extensible feature-based design
- Seamless integration with DDEV and Docker
- Developer-first workflow

## Technology Stack

- Swift 6 — in place.
- SwiftUI — in place.
- Observation (`@Observable`) — in place (`ListModel`).
- Async/await — in place.
- Foundation — in place.
- Process API — in place ([ddev.md](ddev.md): `Process.executableURL` + argument array, no shell).
- OSLog — not adopted; nothing worth logging yet at this size.
- Swift Package Manager ("when the project grows") — plain Xcode project today, no SPM.

> **Review — resolved:** typed throws ([SE-0413](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0413-typed-throws.md))
> in place: `DDEVService.fetchProjects() throws(DDEVServiceError)`, two cases, `ListView` switches
> exhaustively. Rule (typed throws only for small, exhaustively-handled errors) is now the
> project-wide standard in `AGENTS.md`.

## Design Principles

- SwiftUI-first
- AppKit only when a macOS feature requires it — zero AppKit today.
- Native controls and interactions
- Feature-first architecture — matches `Features/`.
- MV: a feature's `@Observable` class is its state ([AGENTS.md](../AGENTS.md#architecture)).
- Value-oriented design (struct by default) — `DDEVProject` is a struct.
- Dependency injection through initializers
- No unnecessary abstractions
- No Storyboards / No Interface Builder

> **Review — resolved:** DI now exists — `App/Container.swift`, a plain `struct` holding the three
> tool-detection services, constructed once in `AppDelegate` and injected explicitly (no
> `.shared`). Adopted once a second/third service (`HomebrewService`, `DockerService`) needed a
> shared instance, per the original "adopt once needed" note below. Detail:
> [`docs/startup.md`](startup.md#composition-root).
>
> **Review — resolved:** the "three composition roots" tension is settled — `Container` is the
> one, deliberately minimal (just the three tool services, not `ListModel` or window controllers).
> `AppEnvironment`/`WindowRegistry`/`DependencyContainer` below were never built as separate
> things; `Container` is what "collapse to one" became.

## Architecture

```
SwiftUI View
    │
    ▼
Model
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

> **Review:** matches today's shape (`ListView` → `ListModel` → `DDEVService`); no separate
> `ProcessRunner` yet (`DDEVService.run(_:_:)` plays that role). Extract once a second service
> needs to shell out too.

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

Entry point and composition: `App`, `AppState`, `AppEnvironment`, `WindowRegistry`,
`DependencyContainer`.

> **Review:** see composition-root note above — likely more structure than the app needs yet.

### Core

`Models`, `Services`, `Process`, `Configuration`, `Logging`, `Errors`, `Utilities`, `Extensions`.
Matches today's `Core/Models` + `Core/Services`; the rest grows in as needed.

### Features

Each owning its own Views, Models, Components:

- Onboarding
- Dashboard
- Projects (today's `List` is the seed — [list.md](list.md))
- Containers
- Logs
- Terminal
- Settings (exists)
- About (exists)

### Shared

`Components`, `Styles`, `Modifiers`, `Assets`.

> **Review — tension with an agreed rule:** [architecture.md](architecture.md#when-to-add-shared)
> keeps `Shared/` absent until something genuinely generic needs it. Don't pre-scaffold.

### Resources / Tests

Not present today (no XCTest target). Add `Tests` when there's logic worth covering.

## Core Services (future)

`ProcessRunner`, `DdevService` (exists as `DDEVService`), `DockerService` (exists),
`HomebrewService` (exists), `ProjectDiscoveryService`, `SettingsService`, `UpdateService`.

> **Review — partially resolved:** `DockerService`/`HomebrewService` exist now
> ([startup.md](startup.md)), both under the same App Sandbox constraint as `DDEVService` —
> [ddev.md](ddev.md#app-sandbox-must-stay-disabled). Both are detection-only (`ToolDetecting`
> conformance) — neither runs Docker/Homebrew commands beyond that yet.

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

Detect Homebrew, Docker Desktop, DDEV; install missing dependencies with approval; choose a
project directory; discover existing DDEV projects; open Dashboard.

> **Review — partially built, scope narrowed:** detection + a first-run wizard exist now
> ([startup.md](startup.md)) — proactive, concurrent, first-launch-only. "Install missing
> dependencies with approval" (auto-fix) was explicitly decided against — detect-and-inform (link
> out) is the ceiling. "Choose a project directory" exists as a preference
> (`ProjectsPreferences`), but is inert — no "create project" feature reads it yet. "Discover
> existing DDEV projects" already works today via `ddev list -j`, unrelated to onboarding. No
> Dashboard.

## Main Features (future)

- Discover DDEV projects automatically (exists — [list.md](list.md))
- Start, stop, restart projects
- View project status (exists, partially — running/stopped/paused; [ddev.md](ddev.md))
- View Docker containers
- Stream logs
- Open project in Finder / Terminal / preferred editor
- Global search
- Native notifications
- Menu Bar integration (exists)
- Multiple native windows (exists)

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

> **Review — unresolved conflict:** "Dock menu" requires a Dock icon; DDock is `LSUIElement`
> (no Dock icon). Needs a decision before Dashboard/multi-window work: stay menu-bar-only
> accessory, or become a regular Dock app with the menu bar as a secondary entry point.

## Performance

Lazy loading, async operations, background process execution, minimal global state, efficient
caching, no polling unless necessary, small binary size, low memory usage.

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
> - SwiftLint is a real dependency, in tension with "Minimal dependencies" — add when style drift
>   is an actual problem.
> - "Strict Swift Concurrency" → accurate term is **Swift 6 language mode**
>   (`SWIFT_VERSION = 6.0`); "Strict Concurrency Checking" was the old Swift 5 opt-in flag.
> - Everything else already followed by current code.

## Vision

DDock should feel like a first-party macOS developer tool — fast, elegant, unobtrusive.
Complements the DDEV CLI rather than replacing it.
