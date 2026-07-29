# Project list

The project list window — DDock's main view today. Owned by `Features/List/ListView.swift` and
`Features/List/ListModel.swift`.

## Wiring

`AppDelegate`'s Project List `AuxWindowController` hosts `ListView` in a plain `NSWindow`; the
right-click menu's "Show Project List…" and the left-click menu's "Open Project List…" both call
into it. `ListView` takes `model: ListModel` as a plain `let`, not `@State` — it's the same shared
instance `AppDelegate` passes to `ProjectsStatusView`, so the window and the menu's status preview
never disagree. `AppDelegate` triggers the fetch explicitly (`showProjectList()`,
`menuWillOpen(_:)`), not either view's own `.task` — see
[architecture.md](architecture.md#entry-point-and-app-shell).

## Model

`ListModel` (`@Observable`, `@MainActor`) holds `projects`, `isLoading`, `error`
(`DDEVServiceError?`). `fetchProjects()` calls `DDEVService.fetchProjects()` and nothing else —
no JSON handling, no knowledge of `ddev`. The typed error is caught with no cast (see
[ddev.md](ddev.md#errors)) and stored as-is.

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
  placement), four columns: Status (icon + full `DDEVStatus` text — Running/Paused/Stopped/
  Starting/Stopping/Unknown, mapped by a private `DDEVStatus` extension kept local to this file so
  the Core model stays UI-agnostic), Name (project name + folder path as a two-line cell — this is
  what makes rows taller, driven by content, not a fixed row-height hack), Domain (`primaryURL`,
  prefixed with a lock icon when it's `https`), and Type (monospaced badge).

  `Table(filteredProjects, selection: $tableSelection)` gives native single-row selection/highlight
  on click. Opening [`ProjectDetailView`](project-detail.md) is **not** tied to row selection — a
  dedicated trailing "info" column (`Image(systemName: "info.circle")` in a borderless `Button`)
  calls `detailWindows.show(project)`, which opens (or refocuses) that project's own window via
  `ProjectDetailWindowManager` — see [project-detail.md](project-detail.md). Clicking elsewhere in
  a row only selects it. `detailWindows: ProjectDetailWindowManager` is injected the same way
  `model` is, from `AppDelegate`.

`ProjectRow` (single-line dot + name/URL + type badge) still exists but is no longer used by
`ListView` — it's `ProjectsStatusView`'s row style for the menu-bar popup, a different, more
compact view.

## Future: `Projects`

[Roadmap](roadmap.md) describes a larger `Projects` feature (start/stop/restart, richer status)
that `List` is the seed of.
