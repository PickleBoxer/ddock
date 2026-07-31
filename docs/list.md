# Project list

The project list window — DDock's main view today. Owned by `Features/List/ListView.swift` and
`Features/List/ListModel.swift`.

## Wiring

`AppDelegate`'s `showProjectList()` calls `container.windowRegistry.show(.projectList, ...)`,
hosting `ListView` in a plain `NSWindow`; the right-click menu's "Show Project List…" and the
left-click menu's "Open Project List…" both call into it. `ListView` takes `model: ListModel` as a
plain `let`, not `@State` — it's the same shared instance `AppDelegate` passes to
`ProjectsStatusView`, so the window and the menu's status preview never disagree. `AppDelegate`
triggers the fetch explicitly (`showProjectList()`, `menuWillOpen(_:)`), not either view's own
`.task` — see [architecture.md](architecture.md#entry-point-and-app-shell).

## Model

`ListModel` (`@Observable`, `@MainActor`) holds `projects`, `isLoading`, `error`
(`DDEVServiceError?`). `fetchProjects()` calls `DDEVService.fetchProjects()` and nothing else —
no JSON handling, no knowledge of `ddev`. The typed error is caught with no cast (see
[ddev.md](ddev.md#errors)) and stored as-is.

**Lifecycle actions.** `start(_:)`/`stop(_:)`/`restart(_:)` each take a `DDEVProject`, track it in
`pendingActions: Set<DDEVProject.ID>` for the duration of the call (`ListView`'s Status column
shows a spinner in place of the status icon while pending), call the matching `DDEVService`
method, then re-fetch `projects` on success. Failures land in `actionError`
(`DDEVServiceError?`), surfaced via its own alert distinct from the initial-load `error`. Gated by
`DDEVProject.isRunning` in the view, not the model — DDEV itself handles a "redundant" call (e.g.
`start` on an already-running project) gracefully, so gating here is a UX choice, not a
correctness one. See [ddev.md](ddev.md#running-commands).

**Two-way refresh with Project Detail.** After a successful action, `refreshProjectDetail:
((DDEVProject.ID) async -> Void)?` — set by `AppDelegate`, not this file — is called so an
already-open Project Detail window for the same project reflects the change too. See
[project-detail.md](project-detail.md#lifecycle-actions).

**Stale-while-revalidate.** `isLoading` starts `true`, not `false` — `ListModel` is constructed
once at app launch (`AppDelegate.projectsModel`), before its first fetch is ever triggered, so
starting `false` let the menu/window's first render land in the "no projects" branch for the gap
before that first fetch's `isLoading = true` took effect (shown before the spinner instead of
after). `fetchProjects()` only sets `isLoading = true` again on a genuinely first load (a private
`hasLoadedOnce` flag, not `projects.isEmpty` — an empty result is still a valid loaded state). A
background refresh that fails doesn't clear cached data or surface the error; only a fetch with
nothing loaded yet does either. Since `ListView` and `ProjectsStatusView` share one instance,
whichever triggers a fetch first updates data the other already displays.

## View states

`ListView` renders based on the shared model's state (`AppDelegate` triggers the fetch, not a
`.task` here):

- **Loading** — centered `ProgressView`.
- **Error** — headline + message, then a case-specific action: `.notInstalled` links to installing
  DDEV; `.invalidOutput` offers "Retry".
- **No projects** / **no search results** — `ContentUnavailableView` (the latter via
  `.search(text:)`).
- **Loaded** — a native `Table` wrapped in a `NavigationStack` (for `.searchable`'s toolbar
  placement), four columns: Status (icon only — full `DDEVStatus` text — Running/Paused/Stopped/
  Starting/Stopping/Unknown — moved to `.accessibilityLabel` instead of visible text, mapped by a
  private `DDEVStatus` extension kept local to this file so the Core model stays UI-agnostic),
  Name (project name + folder path as a two-line cell — this is what makes rows taller, driven by
  content, not a fixed row-height hack), Domain (`primaryURL`, prefixed with a lock icon when it's
  `https`), and Type (`ProjectTypeBadge` — a project type logo, or the type name as a fallback
  badge — shared with [`ProjectDetailView`](project-detail.md#layout)).

  `Table(filteredProjects)` has no `selection:` binding — no row highlighting, no selected state to
  leave dangling. A single click anywhere in a row (`.onTapGesture` on each data column's cell)
  calls `openProjectDetail(project)`, opening (or refocusing) that project's own window via
  `WindowRegistry`. This was a deliberate choice over persistent row selection: per
  [Apple's HIG](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables),
  persistent highlighting is for tables that track "where you are" (hierarchy navigation, or a
  selection a visible detail pane stays in sync with) — neither applies here, since opening a
  project's details spawns an independent window rather than updating something in place.
  `openProjectDetail: (DDEVProject) -> Void` is a closure injected from `AppDelegate` (matching
  `SettingsView`'s `onRunOnboarding` pattern) — `ListView` never sees `WindowRegistry` itself; see
  [project-detail.md](project-detail.md).

  Right-click any cell for a context menu: lifecycle actions first (Start, or Stop/Restart,
  depending on `isRunning`), then a divider, then the Open-in group — Launch in Browser (only
  when running and `primaryURL` is set), Open in Terminal/Finder/Editor, backed by
  `project.approot` — see [open-in.md](open-in.md). It uses the same transient press-state
  highlight `.contextMenu` provides by default, not a persistent selection.

`ProjectRow` (single-line dot + name/URL + type badge) still exists but is no longer used by
`ListView` — it's `ProjectsStatusView`'s row style for the menu-bar popup, a different, more
compact view.

## Future: `Projects`

[Roadmap](roadmap.md) describes a larger `Projects` feature (richer status) that `List` is the
seed of. Start/stop/restart, launch in browser, and logs are all implemented as of this doc.
