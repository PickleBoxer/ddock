# Project detail

Per-project detail window, opened with a single click anywhere in a Project List row — see
[list.md](list.md#view-states). Owned by `Features/ProjectDetail/ProjectDetailView.swift` and
`ProjectDetailModel.swift`; windowing is `App/WindowRegistry.swift`'s job, shared with the app's
other windows.

## Wiring

A regular, non-modal window per project — not a sheet, panel, or split view. Matches Apple's
guidance that a fixed-contents "Info window" (not tracking list selection) should be a regular
window, not a panel; also needed since planned editing wants a window that outlives the list.

`ListView`'s tap gesture calls `openProjectDetail(project)`, a closure `AppDelegate` injects that
calls `container.windowRegistry.show(.projectDetail(project.id), ...)`. `WindowRegistry` keys
`.projectDetail` windows by `DDEVProject.ID`, unlike the app's singleton window kinds — several
projects can be open side by side. Unlike those singleton kinds, `.projectDetail` windows don't
retain their SwiftUI state across close (`WindowKind.retainsStateWhenClosed`) — closing one tears
it down fully, so reopening later fetches fresh data. See
[architecture.md](architecture.md#entry-point-and-app-shell) for `WindowRegistry` itself.

`AppDelegate.openProjectDetail(_:)` looks up or constructs the `ProjectDetailModel` *before*
calling `windowRegistry.show` (not inside its `content` closure) and keeps it in
`openProjectDetailModels: [DDEVProject.ID: ProjectDetailModel]` - `show`'s `content` closure is
only invoked when actually creating a new window, so wiring inside it would never run again for an
already-open window. `WindowRegistry.show` takes an `onClose` closure (a small addition on top of
its existing `NSWindowDelegate` machinery) that evicts the matching entry once the window closes,
keeping this in step with `.projectDetail`'s existing "no state retained across close" behavior.

`.task(id: model.projectName)` (not a bare `.task`) drives the fetch.

## Layout

Header: `ProjectTypeBadge` (the project type's logo, or the type name as a fallback badge when no
`logo-<type>` asset exists in `Assets.xcassets` — add one and it's picked up automatically) beside
the project name. `ProjectTypeBadge` is a top-level view in this file, not private — `ListView`'s
Type column uses it too (`.compact` size vs. this header's `.header` size); see
`docs/architecture.md#when-to-add-shared` for why it lives here rather than a `Shared/` folder.
Below the header, a `TabView`: Runtime (always), Database/Services/URLs (only when that data
exists). Database values use `.textSelection(.enabled)` for copying into a DB client.

Once `detail` has loaded, two `ToolbarItemGroup`s: lifecycle actions first (Start, or Stop/
Restart, depending on `detail.isRunning`), then Open in Terminal/Finder/Editor, backed by
`detail.approot` — see [open-in.md](open-in.md).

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
track `isPerformingAction` for the toolbar's loading state, call the matching `DDEVService`
method, then re-fetch `detail` on success. Failures land in `actionError`, surfaced via its own
alert. Gated by `detail.isRunning` in the view, same reasoning as [list.md](list.md)'s row menu.

**Two-way refresh with the Project List.** After a successful action, `refreshProjectList: (()
async -> Void)?` — set by `AppDelegate`, not this file — is called so the shared `ListModel`
(and therefore `ListView`/`ProjectsStatusView`) reflects the change too, even though the action
was triggered from this window rather than a list row.

## Logs

A separate window (`Features/ProjectLogs/`), not a tab inline here - see
`.scratch/ddev-lifecycle-actions/issues/05-logs-scope-and-ui.md` for why: every tab above is
compact structured data, while logs are a scrollable text blob people keep open as a persistent
reference, not a glance-and-done view.

Opened via a "View Logs" button next to each row in the Services tab
(`openProjectLogs: (_ services: [String], _ selectedService: String) -> Void`, injected by
`AppDelegate` the same way `ListView`'s `openProjectDetail` is) - tapping a specific service's
button opens the window preselected to that service, though its own toolbar `Picker` can switch
to any other service afterward. `WindowRegistry`'s `.projectLogs(DDEVProject.ID)` kind keys these
windows by project id, same as `.projectDetail`, so several can be open side by side; unlike
`.projectDetail`, `ProjectLogsView` owns its own `ProjectLogsModel` via `@State` rather than being
`AppDelegate`-tracked - nothing else needs to reach into a logs window's state, so there's no
two-way refresh or `onClose` eviction to wire here.

`ProjectLogsModel.fetchLogs()` calls `DDEVService.logs(_:service:tail:)` with a hardcoded
`tail: 200` - one-shot, not live-tailing (`ddev logs -f` is unbounded/streaming and out of scope
for this window; see [ddev.md](ddev.md#running-commands)). `.task(id: model.selectedService)`
re-fetches whenever the picker changes service; a toolbar Refresh button re-fetches the current
one on demand. No auto-polling, matching the rest of the app's explicit-refresh-points
philosophy. An empty, error-free result (DDEV's own behavior for a stopped project - confirmed in
[ddev.md](ddev.md#errors)) renders a `ContentUnavailableView`, not an error state.

## The `DDEVProjectDetail` model

Decoded from `ddev describe <project> -j` — richer than `ddev list -j`: PHP/Node versions,
performance mode, database credentials, one `DDEVServiceDetail` per container. The model captures
the full payload; the view shows a subset today — add a tab or field for more, no model changes
needed.

`DDEVServiceDetail.status` is a Docker container state, a different vocabulary from `DDEVStatus`,
so it stays a plain `String` rather than reusing that enum.
