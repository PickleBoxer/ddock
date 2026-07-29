# Project detail

Per-project detail window, opened from the Project List's info button. Owned by
`Features/ProjectDetail/ProjectDetailView.swift`, `ProjectDetailModel.swift`, and
`ProjectDetailWindowManager.swift`.

## Wiring

A regular, non-modal window per project — not a sheet, panel, or split view. Matches Apple's
guidance that a fixed-contents "Info window" (not tracking list selection) should be a regular
window, not a panel; also needed since planned editing wants a window that outlives the list.

`ProjectDetailWindowManager` (`NSObject & NSWindowDelegate`) keeps a `[DDEVProject.ID: NSWindow]`
dictionary, unlike the singleton windows in `AuxWindowController` (Settings/About/List) — several
projects can be open side by side. `show(_:)` refocuses an open window or creates one hosting
`ProjectDetailView(projectName:)`; `windowWillClose(_:)` removes it from the dictionary (keyed by
`NSUserInterfaceItemIdentifier` = `project.id`), so closing fully tears the window down and
reopening later fetches fresh data. `ListView` holds `detailWindows: ProjectDetailWindowManager`,
injected from `AppDelegate` the same way `model` is. Window sizing lives in the manager, not the
view.

`.task(id: model.projectName)` (not a bare `.task`) drives the fetch.

## Layout

Header: the project type's logo — or, since none are bundled yet, the type name as text (add a
`logo-<type>` asset to `Assets.xcassets` and it's picked up automatically) — beside the project
name. Below that, a `TabView`: Runtime (always), Database/Services/URLs (only when that data
exists). Database values use `.textSelection(.enabled)` for copying into a DB client.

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
