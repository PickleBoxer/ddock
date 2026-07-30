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

`.task(id: model.projectName)` (not a bare `.task`) drives the fetch.

## Layout

Header: `ProjectTypeBadge` (the project type's logo, or the type name as a fallback badge when no
`logo-<type>` asset exists in `Assets.xcassets` — add one and it's picked up automatically) beside
the project name. `ProjectTypeBadge` is a top-level view in this file, not private — `ListView`'s
Type column uses it too (`.compact` size vs. this header's `.header` size); see
`docs/architecture.md#when-to-add-shared` for why it lives here rather than a `Shared/` folder.
Below the header, a `TabView`: Runtime (always), Database/Services/URLs (only when that data
exists). Database values use `.textSelection(.enabled)` for copying into a DB client.

Once `detail` has loaded, a `ToolbarItemGroup` adds Open in Terminal/Finder/Editor buttons,
backed by `detail.approot` — see [open-in.md](open-in.md).

## Model

`ProjectDetailModel` (`@Observable`, `@MainActor`) is a fresh instance per window, not shared like
`ListModel`. `isLoading` starts `true` since a freshly-created instance is always about to fetch.
`fetchDetail()` calls `DDEVService.describe(projectName)`.

## The `DDEVProjectDetail` model

Decoded from `ddev describe <project> -j` — richer than `ddev list -j`: PHP/Node versions,
performance mode, database credentials, one `DDEVServiceDetail` per container. The model captures
the full payload; the view shows a subset today — add a tab or field for more, no model changes
needed.

`DDEVServiceDetail.status` is a Docker container state, a different vocabulary from `DDEVStatus`,
so it stays a plain `String` rather than reusing that enum.
