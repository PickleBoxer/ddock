## Project

DDock is a native macOS menu-bar companion for [DDEV](https://ddev.com/): lists local DDEV
projects and their running state, opens Settings/About. Swift 6 (latest language mode). Window
content (`ListView`, `AboutView`, `SettingsView`) is SwiftUI; the app shell (menu bar item, menus,
window management) is AppKit (`AppDelegate`). Accessory app (`LSUIElement`) — no Dock icon by
default, but `WindowRegistry` shows one while a Project List or Project Detail window is open (see
[`docs/architecture.md`](docs/architecture.md#entry-point-and-app-shell)). Targets macOS 26.5+,
Xcode 26. [MIT licensed](LICENSE).

Long-term vision: [`docs/roadmap.md`](docs/roadmap.md) — not built yet, don't assume it exists.

- **Build:** `DDock.xcodeproj`, no XcodeGen, no `Package.swift`. Filesystem-synchronized group
  (`PBXFileSystemSynchronizedRootGroup`) — file moves need no `project.pbxproj` edits.
- **Concurrency:** full Swift 6 language mode (`SWIFT_VERSION = 6.0`),
  `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. See [`docs/architecture.md`](docs/architecture.md#concurrency).
- **Tests:** none. No XCTest target.
- **App icon:** `DDock/DDock.icon/` — Icon Composer bundle, not a flat `.appiconset`.
  `ASSETCATALOG_COMPILER_APPICON_NAME = DDock` points at it by base name.
- **No custom accent color** — system default tint, deliberately (`AccentColor.colorset` removed,
  not left empty).
- **App Sandbox must stay off.** `DDEVService` shells out via `Process`; App Sandbox blocks that.

## Project Philosophy

- Prefer simple, maintainable solutions; preserve existing behavior unless the task changes it.
- Keep SwiftUI views declarative and lightweight; business logic lives in `@Observable` models and
  `Core/` services.
- Respect Swift's actor isolation model; keep expensive/blocking work off the main actor.
- Remove dead code rather than adding compatibility layers.
- **Typed throws only for small, exhaustively-handled errors.** Use `throws(SpecificError)` when
  errors are a closed enum callers actually branch on. Otherwise plain `throws`
  ([SE-0413](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0413-typed-throws.md)).
  See `DDEVService`/`DDEVServiceError`.
- **No manual Liquid Glass on content.** `.glassEffect()`/`GlassEffectContainer` are for
  navigation/chrome (toolbars, floating controls), never Form/list content. Use native semantic
  APIs (`Section("title")`, `LabeledContent`) instead of manual style overrides.
- Follow [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/)
  and [Apple HIG](https://developer.apple.com/design/human-interface-guidelines). `struct` by
  default, `final class` only where reference semantics are needed, one responsibility per type.
  **Reading HIG pages:** `developer.apple.com/design/human-interface-guidelines/*` is a
  JS-rendered SPA - fetching it directly only returns the page title, no guideline text. Fetch the
  mirrored markdown instead, e.g.
  `https://raw.githubusercontent.com/tmaasen/apple-dev-mcp/<commit>/content/universal/<page>.md`
  (or `content/platforms/<platform>/<page>.md`) - find the right path/commit via a web search for
  the page title plus `apple-dev-mcp`, or browse the repo's `content/` tree.
- Comments are single-line. Only comment the non-obvious; never restate the code.

## Architecture

Full detail: [`docs/architecture.md`](docs/architecture.md), [`docs/ddev.md`](docs/ddev.md),
[`docs/list.md`](docs/list.md).

- **Feature-based structure.** `Features/` organized by capability, not technical layer.
- **State ownership.** A feature's `@Observable @MainActor final class` (e.g. `ListModel`) is the
  state — no ViewModel layer, no intermediate binding. Domain data (e.g. `DDEVProject`) is a plain
  `Sendable` struct in `Core/Models`. Trivial views use plain `@State`/`@AppStorage` instead
  (`SettingsView`). Name these types `<Feature>Model`. **Shared across multiple views, the model is
  injected, not `@State`-owned by any one of them** — `ListModel` is one instance owned by
  `AppDelegate`, passed into both `ListView` and `ProjectsStatusView` (`let model:`, not `@State`),
  since both display the same project list and must never disagree. `AppDelegate` triggers the
  fetch explicitly at each display point (`menuWillOpen`, `showProjectList()`), not via `.task`.
- **Core holds cross-cutting infrastructure** — code more than one feature depends on
  (`DDEVService`, `HomebrewService`, `DockerService`, `DDEVProject`, `DDEVProjectDetail`,
  `OpenInService`, `ProjectsPreferences`). Detail: [`docs/ddev.md`](docs/ddev.md),
  [`docs/open-in.md`](docs/open-in.md), [`docs/startup.md`](docs/startup.md).
- **No `Shared/` folder yet** — nothing generic enough to justify one; not pre-scaffolded. Rule:
  [`docs/architecture.md`](docs/architecture.md#when-to-add-shared).
- **Entry point.** `App/DDockApp.swift` only wires `AppDelegate` via `@NSApplicationDelegateAdaptor`
  — its `Scene` body is unused. `AppDelegate` owns the `NSStatusItem`, two `NSMenu`s (right-click
  action menu, left-click menu with a custom-view status item), and windows via `WindowRegistry`
  (Project List, About, Settings, Onboarding Wizard, Project Detail). Detail:
  [`docs/architecture.md`](docs/architecture.md#entry-point-and-app-shell).

## Project Layout

```
DDock/
├── App/            — @main entry point + AppKit shell (AppDelegate, status item, windows,
│                     Container composition root, OnboardingDisposition)
├── Core/
│   ├── Models/     — domain models shared across features (DDEVProject, DDEVProjectDetail)
│   └── Services/   — cross-cutting infrastructure (ToolDetecting: shared detection shape;
│                     DDEVService/HomebrewService/DockerService: tool detection + DDEV exec;
│                     OpenInService: launch terminal/Finder/editor; ProjectsPreferences: default
│                     projects folder, inert until a future create-project feature)
├── Features/
│   ├── List/           — ListView + ListModel (project list window)
│   ├── ProjectDetail/  — ProjectDetailView + ProjectDetailModel (per-project detail pane)
│   ├── ProjectLogs/    — ProjectLogsView + ProjectLogsModel (per-project logs window)
│   ├── Settings/       — SettingsView + LaunchAtLoginService (native Settings scene)
│   ├── Onboarding/     — OnboardingWizardView (first-run tool setup wizard)
│   └── About/          — AboutView (About window)
├── Assets.xcassets/
└── DDock.icon/     — app icon (Icon Composer bundle, not a flat .appiconset)
```

## Additional Documentation

- [`docs/architecture.md`](docs/architecture.md) — app wiring, Core/Features boundary,
  concurrency.
- [`docs/ddev.md`](docs/ddev.md) — DDEVService, the DDEV domain model, App Sandbox constraint.
- [`docs/list.md`](docs/list.md) — the project list feature (view, model, states).
- [`docs/project-detail.md`](docs/project-detail.md) — the per-project detail pane (view, model,
  `DDEVProjectDetail`).
- [`docs/open-in.md`](docs/open-in.md) — the Open in Terminal/Finder/Editor feature
  (`OpenInService`, terminal detection, editor picker).
- [`docs/startup.md`](docs/startup.md) — proactive tool detection and first-run onboarding
  (`Container`, `ToolDetecting`, `HomebrewService`, `DockerService`, `OnboardingDisposition`,
  the onboarding wizard, `ProjectsPreferences`).
- [`docs/roadmap.md`](docs/roadmap.md) — long-term vision, not built, not a spec to implement
  from as-is.
