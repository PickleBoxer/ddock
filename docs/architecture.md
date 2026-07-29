# Architecture

How DDock is wired together. Subsystem docs: [DDEV integration](ddev.md) ·
[project list](list.md). Long-term direction, not built: [roadmap](roadmap.md).

## Entry point and app shell

`DDockApp` (`App/DDockApp.swift`, `@main`) only wires `App/AppDelegate.swift` via
`@NSApplicationDelegateAdaptor` — its `Scene` body is an unused placeholder.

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
- Three `AuxWindowController` instances (Project List, About, Settings) — lazily create and reuse a
  plain `NSWindow` hosting the unchanged `ListView`/`AboutView`/`SettingsView`. `.show()` brings the
  window forward and calls `NSApp.activate()`. `AuxWindowSizing`: `.fixed` (About),
  `.resizable(minSize:)` (Project List), `.autoFit` (Settings — `NSHostingController.sizingOptions
  = [.intrinsicContentSize]`, plus an explicit `layoutSubtreeIfNeeded()` + `setContentSize` at
  creation, since `NSWindow(contentViewController:)` sizes the window before SwiftUI has laid out
  its content and otherwise opens too small).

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
every type is `@MainActor` by default. Subsystem docs note where a type opts out (e.g. `DDEVService`
is `Sendable` to run `Process` off the main actor).
