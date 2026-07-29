## Project

DDock is a native macOS menu-bar companion for [DDEV](https://ddev.com/): it lists local DDEV
projects and their running state, and opens a Settings/About window. Built with **Swift 6** (latest
language mode) and **SwiftUI** only (no AppKit window controllers), runs as a `MenuBarExtra`
accessory. Targets **macOS 26.5+**, builds with the **Xcode 26** toolchain.

- **Build:** `DDock.xcodeproj` is a standard Xcode project — no XcodeGen, no `Package.swift`. The
  target uses a filesystem-synchronized group (`PBXFileSystemSynchronizedRootGroup`), so adding,
  moving, or deleting a `.swift` file under `DDock/` is picked up automatically; there is nothing to
  edit in `project.pbxproj` for file moves.
- **Concurrency:** full Swift 6 language mode (`SWIFT_VERSION = 6.0`), so data-race safety
  violations are hard errors, plus `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. See
  [`docs/architecture.md`](docs/architecture.md#concurrency).
- **Tests:** none yet. There is no XCTest target.
- **App Sandbox must stay off.** `DDEVService` shells out to the `ddev` binary (and `which`) via
  `Process`; App Sandbox blocks launching arbitrary external executables, which broke DDEV detection
  entirely. Don't re-enable the App Sandbox capability in Signing & Capabilities.

## Project Philosophy

- Prefer simple, maintainable solutions over clever ones; preserve existing behavior unless the
  task changes it.
- Keep SwiftUI views declarative and lightweight; business logic lives in `@Observable` models and
  `Core/` services.
- Respect Swift's actor isolation model; keep expensive/blocking work off the main actor.
- Remove dead code rather than adding compatibility layers. Leave the codebase cleaner than you
  found it.
- Comments are single-line — no stacked/multi-line blocks. Only comment the non-obvious (a _why_, a
  gotcha, a load-bearing invariant); never restate the code.

## Architecture

Full detail: [`docs/architecture.md`](docs/architecture.md).

- **Feature-based structure.** `Features/` is organized by user-facing capability (`List`,
  `Settings`, `About`), not by technical layer. Each feature owns its views and, where it has one,
  its `@Observable` view model.
- **Core holds cross-cutting infrastructure.** `Core/Services/DDEVService.swift` (DDEV binary
  discovery + `ddev list` execution) and `Core/Models/DDEVProject.swift` (the DDEV domain model,
  decoded from `ddev list -j`) are depended on by more than one feature, so they live in `Core/`,
  not inside a single feature folder.
- **No `Shared/` folder yet.** There is currently nothing generic enough to justify one. See
  [`docs/architecture.md`](docs/architecture.md#when-to-add-shared) for the rule on when to add it
  back.
- **Entry point.** `App/DDockApp.swift` (`@main`) declares the `MenuBarExtra`, `Settings`, and two
  `Window` scenes (About, Project List). It wires no dependency container — the app is small enough
  that each feature constructs its own `@Observable` model directly.

## Project Layout

```
DDock/
├── App/            — @main entry point (MenuBarExtra + window scenes)
├── Core/
│   ├── Models/     — domain models shared across features (DDEVProject, DDEVListResponse)
│   └── Services/   — cross-cutting infrastructure (DDEVService: DDEV discovery/exec)
├── Features/
│   ├── List/       — ListView + ListModel (project list window)
│   ├── Settings/   — SettingsView (native Settings scene)
│   └── About/      — AboutView (About window)
└── Assets.xcassets/
```

## Additional Documentation

- [`docs/architecture.md`](docs/architecture.md) — app wiring, Core/Features boundary,
  concurrency, DDEV integration flow.
