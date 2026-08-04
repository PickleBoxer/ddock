# Project detail

Per-project detail window, opened with a single click anywhere in a Project List row — see
[list.md](list.md#view-states). Owned by `Features/ProjectDetail/ProjectDetailView.swift` and
`ProjectDetailModel.swift`; windowing is a `WindowGroup` declared in `DDockApp`, shared with the
app's other windows.

## Wiring

A regular, non-modal window per project — not a sheet, panel, or split view. Matches Apple's
guidance that a fixed-contents "Info window" (not tracking list selection) should be a regular
window, not a panel; also needed since planned editing wants a window that outlives the list.

`ListView`'s tap gesture calls `openWindow(value: project.id)` directly
(`@Environment(\.openWindow)`), targeting `WindowGroup(id: "projectDetail", for:
DDEVProject.ID.self)`. This kind keys windows by `DDEVProject.ID`, unlike the app's singleton
window kinds — several projects can be open side by side, and unlike those singleton kinds,
closing one fully tears down its SwiftUI state (confirmed empirically - not just hidden), so
reopening later fetches fresh data. See
[architecture.md](architecture.md#entry-point-and-app-shell) for the Scene itself — including the
"close doesn't mean instant dealloc" caveat: the model can measurably outlive the close by one
further instance until the next window-open event anywhere in the app flushes it.

`AppDelegate.detailModel(for:)` looks up or constructs the `ProjectDetailModel` *before* the
`WindowGroup`'s content closure uses it, and keeps it in
`openProjectDetailModels: [DDEVProject.ID: ProjectDetailModel]` - an already-open project's window
reuses its existing model instance rather than constructing a fresh one. The `WindowGroup`'s
`onDisappear` (in `DDockApp`, not inside this view) calls `AppDelegate.evictDetailModel(for:)`,
keeping this in step with the "no state retained across close" behavior above.

`.task(id: model.projectName)` (not a bare `.task`) drives the fetch.

## Layout

A `Form` with `.formStyle(.grouped)` — the System Settings "General" pane pattern (rounded
sections, drill-down rows with a trailing chevron) — reached via two rounds of `/prototype`
comparison; see `.scratch/project-detail-redesign/map.md` (tabs vs. scrolling page vs. hybrid) and
`.scratch/window-data-freshness/prototype/` (Open-in placement: quick-actions bar vs. inline
section vs. its own drill-down — quick-actions bar won).

First `Section`: a centered identity card — `ProjectTypeBadge` (`.large`), the project name
(bold), and a compact one-line Configuration summary (Type/PHP/Node.js/Performance Mode, joined
with " · "). No status badge here — status lives only in the window's `.navigationSubtitle`,
next to the title, visible even when the window isn't frontmost. Below the identity card, in the
same section, a **quick-actions bar**: one-click buttons for Launch in Browser (only when running
and `primaryURL` is set)/Terminal/Finder/Editor, backed by `detail.approot` — see
[open-in.md](open-in.md). Plain icon-over-text, no per-action tint/color, so they read as one
calm row. These used to be toolbar buttons; moved into the body so they're visible without
checking the toolbar.

Second `Section`: one row each for Services (a summary row — "n/n running" — that drills to a
services list page, itself listing each service as its own drill-down row into `ServiceDetailView`
— not a flat per-service list on the first page), Database (only when present), and URLs (only
when non-empty). Each row is a `RowIcon` (colored-square icon, `Features/ProjectDetail/RowIcon.swift`)
+ label + trailing summary text, pushed via `NavigationLink(value:)`/`navigationDestination(for:)`
— never `NavigationLink(destination:)`, per `swiftui-pro`'s "don't mix the two" guidance. Database
values use `.textSelection(.enabled)` for copying into a DB client, plus quick-connect buttons
from `DatabaseClientLauncher` (see below).

Toolbar: a Refresh button (leading edge, spinner replaces its icon in place — not a bare
`ProgressView()` swapped in for the whole button, which loses the button's own visual chrome —
while `model.isRefreshing`), then, once `detail` has loaded, lifecycle actions (Start, or Stop/
Restart depending on `detail.isRunning`), separated by `ToolbarSpacer(.fixed)` per Apple's own
Liquid Glass toolbar grouping guidance. `.task(id: model.projectName)` drives the on-open fetch;
`.refreshOnAppActivation` (see [architecture.md](architecture.md#data-freshness)) refetches on top
of that whenever the app regains activation from elsewhere. Neither ever blanks the page on
refresh — `fetchDetail()` only sets the page-level `isLoading` on a genuinely first load (the same
`hasLoadedOnce`-gated stale-while-revalidate pattern as `ListModel.fetchProjects()`), separate
from `isRefreshing`, which only drives the button's own spinner.

## Database quick-connect

`DatabaseClientLauncher` (`Features/ProjectDetail/DatabaseClientLauncher.swift`) — feature-scoped,
not `Core/`, since only this view's Database section uses it (see
`docs/architecture.md#core-vs-features-boundary`). One CLI button (`ddev mysql` or `ddev psql`,
chosen from `databaseInfo.databaseType`, never both — mirrors DDEV's own `DBTypes` gating) plus a
button per installed GUI client among TablePlus/Sequel Ace/Querious/DBeaver, pre-checked via
`NSWorkspace.shared.urlForApplication(withBundleIdentifier:)` against confirmed bundle IDs so a
button only appears for an app actually installed — DDEV itself would otherwise fail at the CLI
level with a raw stderr message. GUI launches are fire-and-forget (`Process`, not awaited) since
DDEV's own launcher scripts hand off to `open` and return in under a second. The CLI button opens
a terminal at `approot` rather than auto-running `ddev mysql`/`ddev psql` inside it — that's a
genuinely blocking, interactive process, and auto-typing the command would need per-terminal-app
scripting (Terminal/iTerm2/Ghostty/Warp all differ) that hasn't been researched yet.

## Model

`ProjectDetailModel` (`@Observable`, `@MainActor`) is a fresh instance per window (evicted and
re-created on full close/reopen, per Wiring above), owned by `AppDelegate` and injected into
`ProjectDetailView` as `let model:` - not `@State`-owned by the view itself, matching
`ListModel`'s shared-injection pattern, since a list-triggered lifecycle action needs to reach
this same instance (see Lifecycle actions below). `isLoading` starts `true` since a
freshly-created instance is always about to fetch. `fetchDetail()` calls
`DDEVService.describe(projectName)`.

## Lifecycle actions

`start()`/`stop()`/`restart()` take no arguments (the model already knows its own `projectName`),
track it via the shared `operationTracker: OperationTracker<String>` (keyed by `projectName`) for
the toolbar's loading state, call the matching `DDEVService` method, then re-fetch `detail` on
success. Failures land in `operationTracker.error(for:)`, surfaced via its own alert —
`OperationTracker` is shared with `ListModel` so a start/stop/restart in progress on one project
never clobbers another's error (see `Core/Services/OperationTracker.swift`). Gated by
`detail.isRunning` in the view, same reasoning as [list.md](list.md)'s row menu.

**Two-way refresh with the Project List.** After a successful action, `refreshProjectList: (()
async -> Void)?` — set by `AppDelegate`, not this file — is called so the shared `ListModel`
(and therefore `ListView`/`ProjectsStatusView`) reflects the change too, even though the action
was triggered from this window rather than a list row.

## Logs

A separate window (`Features/ProjectLogs/`), not a tab inline here - see
`.scratch/ddev-lifecycle-actions/issues/05-logs-scope-and-ui.md` for why: every tab above is
compact structured data, while logs are a scrollable text blob people keep open as a persistent
reference, not a glance-and-done view.

Opened via a "View Logs" button next to each row in the Services tab, calling
`openWindow(value:)` directly (`@Environment(\.openWindow)`) with a `ProjectLogsRequest` -
tapping a specific service's button opens the window preselected to that service, though its own
toolbar `Picker` can switch to any other service afterward. `WindowGroup(id: "projectLogs", for:
ProjectLogsRequest.self)` keys these windows by `projectName` **and** `selectedService` together
(not just project id, unlike `.projectDetail`) - `WindowGroup(for:)` only ever hands its content
closure one identity value, and this window needs `services`/`selectedService` at creation time,
not just an id to look something up by. Trade-off: requesting a different service for an
already-open project's logs window now opens a second window rather than updating the first in
place - a minor behavior difference, not the primary flow (the in-window `Picker` covers switching
services once open). Unlike `.projectDetail`, `ProjectLogsView` owns its own `ProjectLogsModel`
via `@State` rather than being `AppDelegate`-tracked - nothing else needs to reach into a logs
window's state, so there's no two-way refresh or eviction to wire here.

`ProjectLogsModel.fetchLogs()` calls `DDEVService.logs(_:service:tail:)` with a hardcoded
`tail: 200` - one-shot, not live-tailing (`ddev logs -f` is unbounded/streaming and out of scope
for this window; see [ddev.md](ddev.md#running-commands)). `.task(id: model.selectedService)`
re-fetches whenever the picker changes service; a toolbar Refresh button re-fetches the current
one on demand; `.refreshOnAppActivation` (see [architecture.md](architecture.md#data-freshness))
re-fetches whenever the app regains activation from elsewhere - a discrete, on-signal refetch,
not live-tailing, so it doesn't cross that boundary. An empty, error-free result (DDEV's own
behavior for a stopped project - confirmed in [ddev.md](ddev.md#errors)) renders a
`ContentUnavailableView`, not an error state.

## The `DDEVProjectDetail` model

Decoded from `ddev describe <project> -j` — richer than `ddev list -j`: PHP/Node versions,
performance mode, database credentials, one `DDEVServiceDetail` per container. The model captures
the full payload; the view shows a subset today — add a tab or field for more, no model changes
needed.

`DDEVServiceDetail.status` is a Docker container state, a different vocabulary from `DDEVStatus`,
so it stays a plain `String` rather than reusing that enum.
