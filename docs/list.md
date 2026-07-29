# Project list

The project list window — DDock's main view today. Owned by `Features/List/ListView.swift` and
`Features/List/ListModel.swift`.

## Wiring

`DDockApp` declares `Window("DDock Project List", id: "project-list-window")` backed by
`ListView`; the `MenuBarExtra` menu's "Show Project List…" opens it. `ListView` constructs its own
`@State private var model = ListModel()` — there's exactly one feature that needs a model right
now, so there's no dependency container to wire it through (see
[architecture.md](architecture.md#entry-point-and-scenes)).

## Model

`ListModel` (`@Observable`, `@MainActor`) holds `projects`, `isLoading`, and `errorMessage`.
`fetchProjects()` calls `DDEVService.fetchProjects()` and does nothing else — no JSON handling, no
knowledge of `ddev` at all. That responsibility lives entirely in [`DDEVService`](ddev.md); if a
decode or process error is thrown, `ListModel` only catches it and surfaces
`error.localizedDescription`.

## View states

`ListView` runs `fetchProjects()` in a `.task` on appear and renders one of three states:

- **Loading** — a centered `ProgressView`.
- **Error** — headline + message + a "Retry" button that re-runs `fetchProjects()`.
- **Loaded** — a `List` of `ProjectRow`.

`ProjectRow` shows: a green/gray dot from `project.isRunning`, the project name, either
`primaryURL` (if non-empty) or `location` as secondary text, and the `type` as an uppercase
monospaced badge. Falling back to `location` matters for stopped projects, where a URL exists in
the model but isn't actually serving anything yet.

## Future: `Projects`

The [roadmap](roadmap.md) describes a larger `Projects` feature (start/stop/restart, richer
status) that this `List` feature is the seed of — nothing here is final, but `ListModel`'s
"view knows nothing about DDEV" boundary is worth preserving as that grows.
