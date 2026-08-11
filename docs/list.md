# Project list

The project list window — DDock's main view today. Owned by `Features/List/ListView.swift` and
`Features/List/ListModel.swift`.

## Wiring

`ListView` is hosted by a singleton `Window("Project List", id: WindowID.projectList)`, declared in
`DDockApp` alongside every other window; the menu bar panel's "Project List" footer button opens it
via `@Environment(\.openWindow)`. `ListView` takes `model: ListModel` as a plain `let`, not
`@State` — it's the same shared instance `AppDelegate` passes into that `Window`'s content
closure and into `ProjectsStatusView`, so the window and the menu's status preview never disagree.
Each surface fetches via `.task` on open, plus refetches whenever the app regains activation from
elsewhere — see [architecture.md](architecture.md#data-freshness). A toolbar button (before the
search field) also refreshes on demand.

**Add Project.** A second toolbar button (`addProject()`, next to Refresh) presents a
directory-only `NSOpenPanel`, starting at the first folder in `ProjectsPreferences.projectFolders`
if any are configured. The chosen folder isn't added to that list - it's unrelated, same as
everywhere else in the app (see [ddev.md](ddev.md)): `fetchProjects()` reads `ddev list` directly,
which picks up any `ddev config`'d project regardless of `projectFolders`. Instead, the folder is
handed straight to `OpenInService.openInTerminal(runningCommand:at:)` running `ddev config` -
there's no signal back from the external terminal once it finishes, so a manual Refresh is what
surfaces the newly configured project.

## Model

`ListModel` (`@Observable`, `@MainActor`) holds `projects`, `isLoading`, `error`
(`DDEVServiceError?`). `fetchProjects()` calls `DDEVService.fetchProjects()` and nothing else —
no JSON handling, no knowledge of `ddev`. The typed error is caught with no cast (see
[ddev.md](ddev.md#errors)) and stored as-is.

**Lifecycle actions.** `start(_:)`/`stop(_:)`/`restart(_:)` each take a `DDEVProject`, track it via
the shared `operationTracker: OperationTracker<DDEVProject.ID>` for the duration of the call
(`ListView`'s Status column shows a spinner in place of the status icon while
`operationTracker.isPending(id)`), call the matching `DDEVService` method, then re-fetch `projects`
on success. Failures land in `operationTracker.error(for:)`, surfaced via its own alert distinct
from the initial-load `error` — `OperationTracker` is shared with `ProjectDetailModel` so a
start/stop/restart in progress on one project never clobbers another's error (see
`Core/Services/OperationTracker.swift`). Gated by `DDEVProject.isRunning` in the view, not the
model — DDEV itself handles a "redundant" call (e.g. `start` on an already-running project)
gracefully, so gating here is a UX choice, not a correctness one. See
[ddev.md](ddev.md#running-commands).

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
  placement), five columns: Status (icon only — full `DDEVStatus` text — Running/Paused/Stopped/
  Starting/Stopping/Unknown — moved to `.accessibilityLabel` instead of visible text, mapped by a
  private `DDEVStatus` extension kept local to this file so the Core model stays UI-agnostic),
  Name (project name + folder path as a two-line cell — this is what makes rows taller, driven by
  content, not a fixed row-height hack), Domain (`primaryURL`, prefixed with a lock icon when it's
  `https` — not sortable, unlike the other three), Type (`ProjectTypeBadge` — a project type
  logo, or the type name as a fallback badge — shared with
  [`ProjectDetailView`](project-detail.md#layout)), and Actions (`rowActions(for:)` — four
  icon-only buttons, Project Info/Terminal/Finder/Editor, backed by `.buttonStyle(.accessoryBar)`
  for a hover highlight; not sortable).

  Status, Name, and Type are sortable via native column-header clicks —
  `Table(..., sortOrder: $sortOrder)` with `TableColumn(_:sortUsing:content:)` and a
  `KeyPathComparator` per column. Status sorts by a private `DDEVStatus.sortRank` (most-active
  first: running, starting, paused, stopping, stopped, unknown — `DDEVStatus` has no inherent
  ordering of its own, it's decoded straight off `ddev describe`'s raw string). Both `DDEVProject`
  and `DDEVStatus` are declared `nonisolated` in `DDEVProject.swift` for this specifically:
  `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` implicitly isolates any type without an explicit
  annotation to the main actor, and an isolated type's `KeyPath`s can't be proven `Sendable` even
  though the type itself conforms to `Sendable` — isolation and Sendable are separate axes, and
  `KeyPathComparator` needs the latter. The `DDEVStatus` display-mapping extension in this file
  needs the same `nonisolated` annotation on itself (a separate declaration from the type), for the
  same reason.

  `Table(..., selection: $selection)` drives navigation directly off that binding
  (`.onChange(of: selection)` calls a private `openProjectDetail(_:)`), rather than a per-column
  `.onTapGesture` — one click anywhere in a row opens (or refocuses) that project's own window via
  `@Environment(\.openWindow)` — `openWindow(value: project.id)`, targeting the Project Detail
  `WindowGroup` keyed by `DDEVProject.ID` (see
  [architecture.md](architecture.md#entry-point-and-app-shell)) — followed by
  `NSApp.activateAfterOpeningWindow()`, since `openWindow` doesn't activate the app or make the new
  window key by itself. Selection also drives the row highlight itself, `.tint(.gray)`'d on the
  `Table` so it reads as a neutral selection rather than the system's blue accent — matching
  Project Detail's own tab-selection style rather than a typical list's accent-colored row. See
  [project-detail.md](project-detail.md).

  Right-click any row for a context menu: lifecycle actions first (Start, or Stop/Restart,
  depending on `isRunning`), then a divider, then the Open-in group — Launch in Browser (only
  when running and `primaryURL` is set), Open in Terminal/Finder/Editor, backed by
  `project.approot` — see [open-in.md](open-in.md). The Actions column's four buttons duplicate
  three of those Open-in actions (not Launch in Browser) plus Project Info, so the most common
  ones don't require a right-click. A third group, after another divider, copies plain text to the
  pasteboard: Copy Location (`project.location`, the same shortened path shown under the project
  name) and Copy Domain (`primaryURL`, only when set) — not surfaced in the Actions column, since
  these are one-off values people paste elsewhere rather than actions taken often enough to
  warrant a dedicated button.

`ProjectRow` (single-line dot + name/URL + type badge) still exists but is no longer used by
`ListView` — it's `ProjectsStatusView`'s row style for the menu-bar popup, a different, more
compact view.
