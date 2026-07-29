## Project

DDock is a native macOS menu-bar companion for [DDEV](https://ddev.com/): it lists local DDEV
projects and their running state, and opens a Settings/About window. Built with **Swift 6** (latest
language mode) and **SwiftUI** only (no AppKit window controllers), runs as a `MenuBarExtra`
accessory. Targets **macOS 26.5+**, builds with the **Xcode 26** toolchain.

The longer-term vision — a fuller DDEV/Docker/Homebrew manager — lives in
[`docs/roadmap.md`](docs/roadmap.md). Everything above describes what's actually built today; don't
assume anything in the roadmap exists yet.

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
- **Typed throws at service boundaries with a small, exhaustively-handled error set.** Use
  `func f() throws(SpecificError) -> T` when a function's errors are a closed enum *and* callers
  actually branch on which case occurred. Keep plain `throws` (`any Error`) when errors are
  open-ended, come from multiple unrelated subsystems, or are only ever propagated/displayed
  generically — forcing those into one enum types the throw but loses information for no caller
  that uses it (see [SE-0413](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0413-typed-throws.md):
  `any Error` "remains a good default for most code"). `DDEVService.fetchProjects()` is the
  reference case: `DDEVServiceError` has exactly two cases, and `ListView` shows different UI per
  case. `DDEVService.run(_:_:)` (private plumbing, its two callers handle failure differently) and
  `Decodable.init(from:)` (protocol-required signature) both stay plain `throws` deliberately —
  don't retrofit typed throws onto either.
- Follow the [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/)
  and [Apple Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines).
  `struct` by default, `final class` only where reference semantics are actually needed (e.g.
  `@Observable` models), one responsibility per type.
- Comments are single-line — no stacked/multi-line blocks. Only comment the non-obvious (a _why_, a
  gotcha, a load-bearing invariant); never restate the code.

## Architecture

Full detail: [`docs/architecture.md`](docs/architecture.md), [`docs/ddev.md`](docs/ddev.md),
[`docs/list.md`](docs/list.md).

- **Feature-based structure.** `Features/` is organized by user-facing capability (`List`,
  `Settings`, `About`), not by technical layer. Each feature owns its views and, where it has one,
  its `@Observable` view model.
- **Core holds cross-cutting infrastructure.** `Core/Services/DDEVService.swift` (DDEV binary
  discovery + `ddev list` execution) and `Core/Models/DDEVProject.swift` (the DDEV domain model,
  decoded from `ddev list -j`) are depended on by more than one feature, so they live in `Core/`,
  not inside a single feature folder. Detail: [`docs/ddev.md`](docs/ddev.md).
- **No `Shared/` folder yet.** There is currently nothing generic enough to justify one, and it's
  deliberately not pre-scaffolded with empty categories. See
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
  concurrency.
- [`docs/ddev.md`](docs/ddev.md) — DDEVService, the DDEV domain model, App Sandbox constraint.
- [`docs/list.md`](docs/list.md) — the project list feature (view, model, states).
- [`docs/roadmap.md`](docs/roadmap.md) — long-term vision beyond today's DDock (Dashboard,
  Containers, Docker/Homebrew integration, etc.), annotated with what's fact-checked against
  current Swift 6/SwiftUI practice and what's still an open decision. Not built; not a spec to
  implement from as-is.
