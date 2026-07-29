## Project

DDock is a native macOS menu-bar companion for [DDEV](https://ddev.com/): it lists local DDEV
projects and their running state, and opens a Settings/About window. Built with **Swift 6** (latest
language mode) and **SwiftUI** only (no AppKit window controllers), runs as a `MenuBarExtra`
accessory with no Dock icon (`LSUIElement`). Targets **macOS 26.5+**, builds with the **Xcode 26**
toolchain. [MIT licensed](LICENSE).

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
- **App icon:** `DDock/DDock.icon/` is an Icon Composer bundle (`icon.json` + an SVG layer), not a
  flat `.appiconset` — the format that renders correctly with the system's current icon treatment
  (automatic light/dark, shading). `ASSETCATALOG_COMPILER_APPICON_NAME = DDock` points at it by the
  bundle's base name, same mechanism as a `.appiconset` reference.
- **No custom accent color, deliberately.** `AccentColor.colorset` was removed rather than left
  empty — the decision is to use the system default tint, not that one hasn't been picked yet.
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
- **Typed throws only for small, exhaustively-handled errors.** Use `throws(SpecificError)` when a
  function's errors are a closed enum callers actually branch on — not just propagate or display.
  Otherwise keep plain `throws`: forcing open-ended or multi-subsystem errors into one enum types
  the throw but loses information no caller uses
  ([SE-0413](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0413-typed-throws.md):
  `any Error` "remains a good default for most code"). Protocol-required signatures
  (`Decodable.init(from:)`) and internal helpers whose callers handle failure differently stay
  plain `throws` too — see `DDEVService`/`DDEVServiceError` for a worked example of both.
- **No manual Liquid Glass on content.** Liquid Glass (`.glassEffect()`, `GlassEffectContainer`) is
  for the navigation/chrome layer (toolbars, floating controls) — never apply it to Form/list
  content. Prefer native semantic APIs (`Section("title")`, `LabeledContent`) over manual style
  overrides (`Text(...).font(.headline)` as a section header, manual `HStack` label/value rows) so
  the system's current materials and spacing render automatically instead of being fought.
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
  `Settings`, `About`), not by technical layer. Each feature owns its views and, where it needs
  state, one `@Observable` model.
- **State ownership.** A feature's `@Observable @MainActor final class` (e.g. `ListModel`) is the
  state: it owns UI-facing state (`isLoading`, `error`) and orchestrates calls into `Core/` services
  directly. Domain data (e.g. `DDEVProject`) is a plain `Sendable` struct in `Core/Models`. Views
  bind to the `@Observable` model directly (`@State private var model = ListModel()`), with no
  intermediate layer. Trivial views need no `@Observable` type at all — `SettingsView` uses plain
  `@State`/`@AppStorage`. Name these types `<Feature>Model`.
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
│   ├── Settings/   — SettingsView + LaunchAtLoginService (native Settings scene)
│   └── About/      — AboutView (About window)
├── Assets.xcassets/
└── DDock.icon/     — app icon (Icon Composer bundle, not a flat .appiconset)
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
