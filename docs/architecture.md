# Architecture

How DDock is wired together. Subsystem docs: [DDEV integration](ddev.md) ·
[project list](list.md) · [app startup](startup.md). Long-term direction, not built:
[roadmap](roadmap.md).

## Entry point and app shell

`DDockApp` (`App/DDockApp.swift`, `@main`) only wires `App/AppDelegate.swift` via
`@NSApplicationDelegateAdaptor` — its `Scene` body is an unused placeholder.

**`Container`** (`App/Container.swift`) is the composition root: a plain `struct` holding the
three tool-detection services (`ddevService`/`homebrewService`/`dockerService`) plus
`windowRegistry` (a `WindowRegistry`, below), constructed once as `AppDelegate`'s first stored
property and injected explicitly wherever a service or window is needed. Detail:
[startup.md](startup.md#composition-root).

**Why AppKit, not `MenuBarExtra`.** Left-click and right-click need different content;
`MenuBarExtra` has no secondary-click hook, so this needs `NSStatusItem` directly. AppKit menu
actions can't reach SwiftUI's `openWindow(id:)`, so window management moved to AppKit too.
Left/right-click differentiation isn't itself HIG-mandated — it's a common third-party convention
(Bartender, iStat Menus) — but once chosen, it forces this architecture.

**Both clicks show a real `NSMenu`**, not a menu for one and a popover/panel for the other — same
mechanism macOS's own Wi-Fi/Battery status items use to stay visually consistent while one shows
more content. Rich content is a custom-view `NSMenuItem`, not a different presentation technology.

**`AppDelegate`** owns:

- The `NSStatusItem` (template `shippingbox.fill` image), dispatching on
  `NSApp.currentEvent?.type`.
- **Right-click** → `contextMenu`: Show Project List / About DDock / Settings / Quit. Built once,
  cached.
- **Left-click** → `statusMenu`: shows DDock status generally, just the project list for now. A
  custom-view `NSMenuItem` hosting `ProjectsStatusView` on top, a plain `NSMenuItem` ("Open Project
  List...") below. The actionable item stays plain so it keeps native hover highlighting
  (custom-view items lose it).
- **One shared `ListModel`** (`AppDelegate.projectsModel`) — `ProjectsStatusView` (the menu) and
  `ListView` (the window) both take it as `let model:`, not `@State`, so they always show the same
  data. `AppDelegate` triggers the fetch explicitly at each display point — `menuWillOpen(_:)`
  (`NSMenuDelegate`) for the menu, inside `showProjectList()` for the window — not via `.task` in
  either view. `ListModel.fetchProjects()` gates `isLoading` on having loaded at all, not on
  `projects` being empty (see [list.md](list.md)) — reopening either one shows the last-known list
  while refreshing in the background.
- Both menus show via the same trick: assign to `statusItem.menu`, `button.performClick(nil)`,
  then clear `statusItem.menu` to `nil` — otherwise every click would show that menu automatically.
- **`WindowRegistry`** (`App/WindowRegistry.swift`, a property on `Container`) creates/reuses one
  `NSWindow` per `WindowKind` — `.projectList`/`.about`/`.settings`/`.onboarding` (singleton,
  retain SwiftUI state across close/reopen), `.projectDetail(DDEVProject.ID)`, and
  `.projectLogs(DDEVProject.ID)` (both several open side by side, rebuilt fresh each time).
  `AuxWindowSizing`: `.fixed` (About), `.resizable(minSize:)` (Project List, Project Detail,
  Project Logs), `.autoFit` (Settings, Onboarding Wizard —
  `NSHostingController.sizingOptions = [.intrinsicContentSize]`, plus an explicit
  `layoutSubtreeIfNeeded()` + `setContentSize` at creation, since `NSWindow(contentViewController:)`
  sizes the window before SwiftUI has laid out its content and otherwise opens too small). Project
  List, Project Detail, and Project Logs are **Dock-worthy**: `NSApp.activationPolicy` flips to
  `.regular` before activating/ordering front and reverts to `.accessory` once no Dock-worthy
  window remains visible (derived from actual window visibility, not a separate counter); the
  status item and its menus never touch this. `show(_:title:sizing:onClose:content:)` takes an
  optional `onClose` closure, fired once from `windowWillClose` for a window whose entry is
  actually torn down — lets a caller evict its own per-window state (e.g. `AppDelegate`'s tracked
  `ProjectDetailModel`s) without `WindowRegistry` knowing what that state is. `AppDelegate` is
  `WindowRegistry`'s only direct consumer — `ListView` gets an `openProjectDetail: (DDEVProject)
  -> Void` closure instead, matching `SettingsView`'s `onRunOnboarding` pattern. Detail:
  [list.md](list.md), [project-detail.md](project-detail.md).
- **`projectsModel` is a `lazy var`, not a plain `let`** — it needs `container.ddevService`, only
  reachable once `self` is fully constructed (a plain stored property's initializer expression
  can't reference another stored property).
- At launch, a fire-and-forget `Task {}` runs `OnboardingDisposition.shouldShowWizard(container:)`
  and shows the onboarding wizard window if needed — never gates the status item above, which
  always appears regardless of outcome. Detail: [startup.md](startup.md#onboarding-disposition).

## Core vs. Features boundary

- **`Features/`** — grouped by capability, not file type. A feature owns its view(s) and, if
  needed, one `@Observable` model (state-ownership rule: [AGENTS.md](../AGENTS.md#architecture)).
  Nothing under `Features/` is imported by another feature.
- **`Core/`** — code more than one feature depends on: `DDEVService`, `DDEVProject`. Detail:
  [ddev.md](ddev.md).

### When to add `Shared/`

No `Shared/` folder yet. Add it only for code with no dependency on the DDEV domain or a specific
feature. If only two features use something, put it in whichever feature owns the concept, or
promote to `Core/` if it's infrastructure — don't create `Shared/` speculatively.

## Concurrency

Full Swift 6 language mode (`SWIFT_VERSION = 6.0`), `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` —
every type is `@MainActor` by default. `DDEVService`/`HomebrewService`/`DockerService` conform to
`Sendable` (via `ToolDetecting`) but in practice still run `@MainActor`-isolated under this
default — confirmed empirically, not by design: `nonisolated`/`actor` were tried and rejected by
the compiler, since decoding `DDEVService`'s response types requires a main-actor caller under
this project's `InferIsolatedConformances` setting. See [ddev.md](ddev.md#concurrency).
