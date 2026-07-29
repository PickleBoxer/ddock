# Project detail

Per-project detail dialog, opened by tapping a project in the Project List. Owned by
`Features/ProjectDetail/ProjectDetailView.swift` and `ProjectDetailModel.swift`.

## Wiring

`ListView` tracks `@State private var selectedProject: DDEVProject?`; each row is wrapped in a
`Button` that sets it on tap. A `.sheet(item: $selectedProject)` presents
`ProjectDetailView(projectName:)` as a dialog — `DDEVProject`'s existing `Identifiable`
conformance is what `.sheet(item:)` needs. `ProjectDetailView` wraps its content in a
`NavigationStack` with a "Done" toolbar button (`@Environment(\.dismiss)`) — macOS sheets have no
swipe-to-dismiss, so this is the only way to close it.

`.task(id: model.projectName)` (not a bare `.task`) drives the fetch — restarts whenever the id
changes, which is a documented guarantee; a plain `.task`'s "runs on appearance" semantics were
ambiguous enough in an earlier version of this feature (a `NavigationSplitView` detail pane) to
leave a real blank-render bug, fixed by moving to a dialog instead.

## Model

`ProjectDetailModel` (`@Observable`, `@MainActor`) is **not** shared like `ListModel` — a fresh
instance per sheet presentation, since only one project's detail is ever shown at a time.
`isLoading` starts `true`, not `false`: a freshly-created instance is always about to fetch, and
starting `false` left a gap (not loading, no error, no detail) matching none of the view's render
branches until the fetch actually started — the direct cause of the blank-render bug above.
`fetchDetail()` calls `DDEVService.describe(projectName)`.

## The `DDEVProjectDetail` model

Decoded from `ddev describe <project> -j`, a richer payload than `ddev list -j`: PHP/Node
versions, performance mode, full database credentials (`DDEVDatabaseInfo`), and one
`DDEVServiceDetail` per Docker container (web, db, redis, etc. — image, status, ports).

The model captures the full payload; `ProjectDetailView` only displays a subset today (Runtime,
Database, Services, URLs). Add sections to the view for more fields — no service or model changes
needed, they're already decoded.

`DDEVServiceDetail.status` is a Docker container state ("running", "exited") — a different
vocabulary from `DDEVStatus` (which describes the whole project), so it's a plain `String`, not
force-fit onto that enum.
