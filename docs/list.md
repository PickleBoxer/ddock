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

**Stale-while-revalidate.** `fetchProjects()` sets `isLoading = true` only on a genuinely first
load (a private `hasLoadedOnce` flag, not `projects.isEmpty` — an empty result is still a valid
loaded state). A background refresh that fails doesn't clear cached data or surface the error;
only a fetch with nothing loaded yet does either. Since `ListView` and `ProjectsStatusView` share
one instance, whichever triggers a fetch first updates data the other already displays.

## View states

`ListView` renders based on the shared model's state (`AppDelegate` triggers the fetch, not a
`.task` here):

- **Loading** — centered `ProgressView`.
- **Error** — headline + message, then a case-specific action: `.notInstalled` links to installing
  DDEV; `.invalidOutput` offers "Retry".
- **Loaded** — a full-width `List` of `ProjectRow`, each wrapped in a `Button` (`.buttonStyle(.plain)`
  so it doesn't look like a button). Tapping one sets `selectedProject`, which drives a
  `.sheet(item:)` presenting [`ProjectDetailView`](project-detail.md) as a dialog — not a
  side-by-side detail pane; `DDEVProject`'s existing `Identifiable` conformance is what
  `.sheet(item:)` needs, no extra plumbing.

`ProjectRow`: green/gray dot from `isRunning`, name, `primaryURL` or `location` as secondary text,
`type` as an uppercase monospaced badge.

## Future: `Projects`

[Roadmap](roadmap.md) describes a larger `Projects` feature (start/stop/restart, richer status)
that `List` is the seed of.
