# Architecture

How DDock is wired together. Subsystem docs: [DDEV integration](ddev.md) ·
[project list](list.md) · [app startup](startup.md).

## Patterns used

- **MV, not MVVM.** A feature's state is a plain `@Observable — no ViewModel layer, no intermediate binding.
- **Composition root.** `Container` (a `struct`) holds every cross-cutting service and
  `WindowRegistry`, constructed once and injected through initializers — optional `.shared`, optional service
  locator need to decide.
- can be chaged: **Shared vs. per-instance state.** A model used by more than one view is injected as `let
model:` and owned by `AppDelegate`, never `@State`-owned by a view (`ListModel`). A model scoped
  to one window is either `AppDelegate`-tracked and evicted on close (`ProjectDetailModel`) or
  owned by the view itself via `@State` when nothing else needs to reach it (`ProjectLogsModel`).
- **Protocol-based tool detection.** `ToolDetecting` (`func status() async -> ToolStatus`) is
  conformed to by every tool-facing service (`DDEVService`, `HomebrewService`, `DockerService`),
  so callers treat all three uniformly.
- **Typed throws for closed error sets.** `throws(DDEVServiceError)` etc. — used where a caller
  branches over every case; plain `throws` otherwise.
- **Value types for domain data.** `DDEVProject`, `DDEVProjectDetail` are `Sendable` structs.
- **Window-kind registry.** One `NSWindow` per `WindowKind`, created/reused through
  `WindowRegistry` rather than ad hoc `NSWindow`/`openWindow(id:)` call sites.
- can be changed: **Explicit refresh, no polling.** Views never fetch via `.task` alone; `AppDelegate` (or a
  window's own explicit trigger) drives fetches at defined points (`menuWillOpen`,
  `showProjectList()`, window open).

## Entry point and app shell

`DDockApp` (`App/DDockApp.swift`, `@main`) wires `App/AppDelegate.swift` via
`@NSApplicationDelegateAdaptor`; its `Scene` body is an unused placeholder. All menu bar and
window-management code is AppKit — `NSStatusItem`/`NSMenu` have no SwiftUI equivalent with the
per-click behavior this app needs (independent left/right-click menus; a `NSMenu`, not a
popover/panel, for the richer of the two), and AppKit menu actions can't call SwiftUI's
`openWindow(id:)`, so window management lives in AppKit too (`WindowRegistry`).

`AppDelegate` owns:

- The `NSStatusItem` (template `shippingbox.fill` image), dispatching on
  `NSApp.currentEvent?.type`.
- **Right-click** → `contextMenu`: Show Project List / About DDock / Settings / Quit. Built once,
  cached.
- **Left-click** → `statusMenu`: a custom-view `NSMenuItem` hosting `ProjectsStatusView` on top, a
  plain `NSMenuItem` ("Open Project List...") below. The actionable item stays plain so it keeps
  native hover highlighting (custom-view items lose it).
- Both menus show via the same mechanism: assign to `statusItem.menu`,
  `button.performClick(nil)`, then clear `statusItem.menu` back to `nil` so it doesn't show
  automatically on every click.
- **One shared `ListModel`** (`AppDelegate.projectsModel`, a `lazy var` since it depends on
  `container.ddevService`) — `ProjectsStatusView` and `ListView` both take it as `let model:`.
  `AppDelegate` triggers the fetch explicitly at each display point (`menuWillOpen(_:)`, inside
  `showProjectList()`), never via `.task` in either view.
- **`WindowRegistry`** (`App/WindowRegistry.swift`, a property on `Container`) creates/reuses one
  `NSWindow` per `WindowKind`: `.projectList`/`.about`/`.settings`/`.onboarding` are singletons
  that retain SwiftUI state across close/reopen; `.projectDetail(DDEVProject.ID)` and
  `.projectLogs(DDEVProject.ID)` are keyed by project id, several open side by side, torn down
  fully on close. `AuxWindowSizing`: `.fixed` (About), `.resizable(minSize:)` (Project List,
  Project Detail, Project Logs), `.autoFit` (Settings, Onboarding Wizard —
  `NSHostingController.sizingOptions = [.intrinsicContentSize]` plus an explicit
  `layoutSubtreeIfNeeded()` + `setContentSize` at creation, since `NSWindow(contentViewController:)`
  sizes the window before SwiftUI lays out content). Project List, Project Detail, and Project
  Logs are Dock-worthy: `NSApp.activationPolicy` flips to `.regular` while any of them is visible
  and reverts to `.accessory` once none remain — the status item and its menus never touch this.
  `show(_:title:sizing:onClose:content:)` takes an optional `onClose`, fired once from
  `windowWillClose` for a window whose entry is actually torn down, so a caller can evict its own
  per-window state (e.g. `AppDelegate`'s tracked `ProjectDetailModel`s) without `WindowRegistry`
  knowing what that state is. `AppDelegate` is `WindowRegistry`'s only direct consumer — features
  get closures instead (`ListView` takes `openProjectDetail: (DDEVProject) -> Void`, matching
  `SettingsView`'s `onRunOnboarding`). Detail: [list.md](list.md), [project-detail.md](project-detail.md).
- At launch, a fire-and-forget `Task {}` runs `OnboardingDisposition.shouldShowWizard(container:)`
  and shows the onboarding wizard window if needed — this never gates the status item, which
  always appears regardless of outcome. Detail: [startup.md](startup.md#onboarding-disposition).

## Core vs. Features boundary

- **`Features/`** — grouped by capability, not file type. A feature owns its view(s) and, if
  needed, one `@Observable` model. Nothing under `Features/` is imported by another feature.
- **`Core/`** — code more than one feature depends on: `DDEVService`, `HomebrewService`,
  `DockerService`, `OpenInService`, `ProjectsPreferences`, `DDEVProject`, `DDEVProjectDetail`.
  Detail: [ddev.md](ddev.md).

### When to add `Shared/`

No `Shared/` folder exists. Add it only for code with no dependency on the DDEV domain or a
specific feature. If only two features use something, put it in whichever feature owns the
concept, or promote to `Core/` if it's infrastructure — don't create `Shared/` speculatively.

## Concurrency

Full Swift 6 language mode (`SWIFT_VERSION = 6.0`), `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` —
every type is `@MainActor` by default. `DDEVService`/`HomebrewService`/`DockerService` conform to
`Sendable` (via `ToolDetecting`) but run `@MainActor`-isolated in practice, since decoding their
`Decodable` response types requires a main-actor caller under this project's
`InferIsolatedConformances` setting. See [ddev.md](ddev.md#concurrency).

`DDEVService`'s `start`/`stop`/`restart`/`logs` are the one exception: their shared
`runToCompletion(_:_:)` helper is `@concurrent`, guaranteeing it runs on the concurrent thread
pool, since their warm-case latency (~20-28s for `start`/`restart`) would otherwise freeze the
whole app. `nonisolated` alone isn't sufficient for this: this project also sets
`SWIFT_APPROACHABLE_CONCURRENCY = YES`, which enables the `NonisolatedNonsendingByDefault`
upcoming feature — under it, a plain `nonisolated async` function runs on the *caller's* actor by
default, not the concurrent pool, so `runToCompletion`'s blocking `Process` calls would otherwise
still execute on `@MainActor` (confirmed empirically — see
[`.scratch/ddev-nonblocking-actions/spec.md`](../.scratch/ddev-nonblocking-actions/spec.md)).
`@concurrent` forces genuine off-actor execution regardless of caller. Safe because none of the
four decode JSON — the constraint above doesn't apply to them.

Each project's in-flight `start`/`stop`/`restart` call and its own error are tracked by
`OperationTracker<ID>` (`Core/Services/OperationTracker.swift`) — one instance per model
(`ListModel`, `ProjectDetailModel`), keyed by `DDEVProject.ID`/`projectName` respectively, storing
`pendingIDs`/`errors` per id so two projects' concurrent actions can never clobber each other's
state.
