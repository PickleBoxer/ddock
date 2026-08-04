# Architecture

How DDock is wired together. Subsystem docs: [DDEV integration](ddev.md) ·
[project list](list.md) · [app startup](startup.md).

## Patterns used

- **MV, not MVVM.** A feature's state is a plain `@Observable @MainActor final class` (e.g.
  `ListModel`) — no ViewModel layer, no intermediate binding.
- **Composition root.** `Container` (a `struct`) holds cross-cutting services
  (`ddevService`/`toolchain`), constructed once in `AppDelegate` and injected through
  initializers — no `.shared`, no service locator.
- **Shared vs. per-instance state.** A model used by more than one view is injected as `let
  model:` and owned by `AppDelegate`, never `@State`-owned by a view (`ListModel`). A model scoped
  to one window is either `AppDelegate`-tracked and evicted when its window disappears
  (`ProjectDetailModel`) or owned by the view itself via `@State` when nothing else needs to reach
  it (`ProjectLogsModel`).
- **One type per detection concern, not one class per tool.** `Toolchain` (`Core/Services/Toolchain.swift`)
  detects `ddev`/`docker`/`homebrew` via a single enum-dispatched `status(_ tool:)` — not a
  protocol conformed to by three near-identical classes. `DDEVService` is a separate,
  execution-only type (it doesn't know whether `ddev` is installed, only how to run it).
  See [ddev.md](ddev.md), [startup.md](startup.md).
- **Shared low-level process execution.** `Shell` (`Core/Services/Shell.swift`) is the one place
  that constructs a `Process` — `Toolchain`, `DDEVService`, and `ExecutablePathResolver` all call
  through it rather than each building their own.
- **Naming signals layer.** "Service" is reserved for feature-facing types with real behavior
  (`DDEVService`, `OpenInService`); low-level infrastructure (`Shell`, `Toolchain`,
  `ExecutablePathResolver`) doesn't carry the suffix.
- **Typed throws for closed error sets.** `throws(DDEVServiceError)` etc. — used where a caller
  branches over every case; plain `throws` otherwise.
- **Value types for domain data.** `DDEVProject`, `DDEVProjectDetail` are `Sendable` structs.
- **Native Scenes for windows.** Every window is a `Window`/`WindowGroup` declared in `DDockApp` —
  no custom window-management layer. Singleton kinds (Project List, About, Settings, Onboarding)
  are plain `Window`s; kinds with several simultaneous instances (Project Detail, Project Logs)
  are `WindowGroup(id:for:)`, keyed by a `Hashable`/`Codable` identity value.
- **Explicit refresh, no polling.** Views don't rely on a Scene's default lazy instantiation for
  fresh data; `AppDelegate`/each window's `onAppear` re-triggers a fetch at defined points, so
  reopening a window shows last-known data while refreshing in the background.

## Entry point and app shell

`DDockApp` (`App/DDockApp.swift`, `@main`) wires `App/AppDelegate.swift` via
`@NSApplicationDelegateAdaptor` and declares every Scene in the app: one `MenuBarExtra`, four
singleton `Window`s, and two keyed `WindowGroup`s. There is no custom window-management layer —
`WindowRegistry` (an `NSWindow`-per-kind AppKit class) was replaced by native Scenes; see the
[Concurrency](#concurrency) section's neighbor, `.scratch/app-shell-simplification/`, for the
design work behind this.

**The menu bar is one unified `MenuBarExtra`, not two `NSMenu`s.** Left-click and right-click show
the same panel — there's no differentiated action menu anymore, so nothing about the menu itself
needs AppKit. `.menuBarExtraStyle(.window)` (not `.menu`): the panel hosts a scrollable project
list with per-row context menus, which a real `NSMenu` can't reliably do.

`AppDelegate` owns:

- **`Container`** (`let container = Container()`) — not `private`, since `DDockApp`'s Scenes read
  `container.toolchain`/`container.ddevService` directly.
- **One shared `ListModel`** (`AppDelegate.projectsModel`, a `lazy var` since it depends on
  `container.ddevService`) — `ProjectsStatusView` (the menu bar panel) and `ListView` (the Project
  List window) both take it as `let model:`. Each surface re-fetches on its own `onAppear`
  (stale-while-revalidate), not from a central trigger point.
- **`openWindow: OpenWindowAction?`** — captured from `DDockApp`'s `@Environment(\.openWindow)` on
  every `body` evaluation. `applicationDidFinishLaunching` has no View context of its own, so this
  is how its onboarding auto-check (below) can open a Scene.
- **`openProjectDetailModels: [DDEVProject.ID: ProjectDetailModel]`** — a Project-List-triggered
  lifecycle action needs to reach an already-open Project Detail window's model for the same
  project (two-way refresh). Looked up/created in `detailModel(for:)`, evicted in the Project
  Detail `WindowGroup`'s `onDisappear` (declared in `DDockApp`, not inside `ProjectDetailView`
  itself — see [project-detail.md](project-detail.md)).
- **`dockWorthyWindowCount: Int`** — Project List, Project Detail, and Project Logs flip
  `NSApp.activationPolicy` to `.regular` (Dock icon shown) while at least one is visible, reverting
  to `.accessory` once none remain. A counter, not a per-kind flag, since Project Detail/Logs can
  have several simultaneous instances — closing one must not drop the Dock icon while another's
  still open. Incremented/decremented via `onAppear`/`onDisappear` at each Dock-worthy Scene's
  declaration site in `DDockApp`, not inside the feature views — an app-shell concern, not a
  feature concern.
- At launch, a fire-and-forget `Task {}` runs `OnboardingDisposition.shouldShowWizard(container:)`
  and calls `openWindow?(id: WindowID.onboarding)` if needed — this never gates the menu bar item,
  which always appears regardless of outcome. Detail: [startup.md](startup.md#onboarding-disposition).

**`openWindow` doesn't activate the app or make the new window key by itself** — confirmed
empirically. `NSApplication.activateAfterOpeningWindow()` (`App/NSApplication+WindowActivation.swift`)
is called at every `openWindow(...)` call site to compensate.

**Sizing.** Every Scene sets `.windowResizability` + either `.defaultSize`/`.frame(minWidth:minHeight:)`
(resizable: Project List, Project Detail, Project Logs) or `.frame(width:height:)` +
`.windowResizeBehavior(.disabled)` (fixed: About, Settings; auto-fit-to-content: Onboarding — no
AppKit workaround needed here, unlike the old `NSHostingController.sizingOptions` approach, since
SwiftUI Scenes size to content before presenting). Every Scene also sets
`.defaultLaunchBehavior(.suppressed)`, so none of them auto-opens just for being declared — only
the menu bar item appears at launch, until the user (or the onboarding auto-check) explicitly
opens one.

**Keyed windows.** `WindowGroup(id: "projectDetail", for: DDEVProject.ID.self)` and
`WindowGroup(id: "projectLogs", for: ProjectLogsRequest.self)` support several simultaneous
instances and fully tear down state on close (confirmed empirically — not just hidden). Project
Logs' identity bundles `projectName` + `selectedService` (not just the project id), since
`WindowGroup(for:)` only ever hands its content closure one value and this window needs more than
an identity to construct fresh — see [project-detail.md](project-detail.md).

**Close doesn't mean instant dealloc.** `AppDelegate.evictDetailModel(for:)` fires synchronously
from `onDisappear` on every close, but the backing model can still measurably outlive that call by
one further instance — confirmed with `heap`/`ps` against a running build: closing a Project
Detail window doesn't drop its `ProjectDetailModel` instance count immediately, and process RSS
holds steady rather than falling. Opening *any* window afterward (same kind or not) flushes it —
instance count and RSS both settle back down at that point. This is SwiftUI's own `WindowGroup`
scene bookkeeping lagging behind `onDisappear`, not a DDock-side leak: it's bounded to roughly one
dangling instance per window kind at a time, never accumulates across repeated open/close cycles,
and self-heals on the next window-open event. Not worth fighting — forcing earlier deallocation
would mean working against SwiftUI's own scene lifecycle for a cosmetic, self-bounded effect.

## Data freshness

No surface persists or polls DDEV project state — see `.scratch/window-data-freshness/map.md` for
the full decision. Every surface layers up to three refresh points, all cheap:

1. **On open** — every surface fetches when it first appears (`.task`/`.task(id:)`, never a bare
   `Task {}` inside `.onAppear`, so an in-flight fetch cancels if the view disappears first). The
   menu bar panel (`ProjectsStatusView`) refetches on *every* appearance since `MenuBarExtra(.window)`
   content reappears fresh per click — already correct, a past deliberate decision (see
   `.scratch/app-shell-simplification/issues/12-projects-status-view-redesign.md`).
2. **On app activation** — `View.refreshOnAppActivation(_:)` (`Core/RefreshOnActivation.swift`)
   refetches whenever the app regains activation from a *different* app
   (`NSApplication.didBecomeActiveNotification`, consumed via `NotificationCenter`'s modern
   `notifications(named:)` async sequence, not Combine — this is the app's only
   `NotificationCenter` usage). Deliberately app-level, not per-window key state: switching
   between two of DDock's own windows never means external state (e.g. a `ddev stop` run in
   Terminal) could have changed, so that granularity would just waste `ddev` CLI calls. Wrapped in
   `.task`, so it costs nothing once the view disappears — no timer, ever.
3. **Manual refresh** — a toolbar button on the List window (before the search field), the Detail
   window, and the Logs window (pre-existing) for on-demand certainty without switching apps.

**Known gap, not pursued**: none of this cancels an in-flight `ddev` subprocess if a window closes
mid-fetch — `Shell.run`/`Process` isn't cancellation-aware today, so cancelling the calling `Task`
only stops DDock from using the result, not the subprocess itself. A real fix for genuinely
minimal resource usage, but a deeper change than this destination covered.

## Core vs. Features boundary

- **`Features/`** — grouped by capability, not file type. A feature owns its view(s) and, if
  needed, one `@Observable` model. Nothing under `Features/` is imported by another feature.
- **`Core/`** — code more than one feature depends on: `DDEVService`, `Toolchain`, `Shell`,
  `ExecutablePathResolver`, `OpenInService`, `ProjectsPreferences`, `DDEVProject`,
  `DDEVProjectDetail`. Detail: [ddev.md](ddev.md), [startup.md](startup.md).

### When to add `Shared/`

No `Shared/` folder exists. Add it only for code with no dependency on the DDEV domain or a
specific feature. If only two features use something, put it in whichever feature owns the
concept, or promote to `Core/` if it's infrastructure — don't create `Shared/` speculatively.

## Concurrency

Full Swift 6 language mode (`SWIFT_VERSION = 6.0`), `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` —
every type is `@MainActor` by default. `Toolchain`/`DDEVService` run `@MainActor`-isolated in
practice, since decoding `Decodable` response types requires a main-actor caller under this
project's `InferIsolatedConformances` setting. See [ddev.md](ddev.md#concurrency).

`Shell.run(_:_:)` is the one exception: `@concurrent`, guaranteeing it runs on the concurrent
thread pool, since `DDEVService`'s `start`/`stop`/`restart`/`logs` calls through it can run for
tens of seconds — blocking the main actor that long would freeze the whole app. `nonisolated`
alone isn't sufficient for this: this project also sets `SWIFT_APPROACHABLE_CONCURRENCY = YES`,
which enables the `NonisolatedNonsendingByDefault` upcoming feature — under it, a plain
`nonisolated async` function runs on the *caller's* actor by default, not the concurrent pool, so
`Shell.run`'s blocking `Process` calls would otherwise still execute on `@MainActor` (confirmed
empirically — see [`.scratch/ddev-nonblocking-actions/spec.md`](../.scratch/ddev-nonblocking-actions/spec.md)).
`@concurrent` forces genuine off-actor execution regardless of caller. Safe because none of
`Shell.run`'s callers decode JSON inside it — decoding always happens back in the caller, after
the `await`, once execution has resumed on the caller's own isolation.

Each project's in-flight `start`/`stop`/`restart` call and its own error are tracked by
`OperationTracker<ID>` (`Core/Services/OperationTracker.swift`) — one instance per model
(`ListModel`, `ProjectDetailModel`), keyed by `DDEVProject.ID`/`projectName` respectively, storing
`pendingIDs`/`errors` per id so two projects' concurrent actions can never clobber each other's
state.
