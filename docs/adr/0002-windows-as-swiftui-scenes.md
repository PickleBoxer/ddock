# Windows are declared as SwiftUI Scenes, not an AppKit registry

DDock declares every window (list, add-ons, about, settings, onboarding, project detail, logs)
as a `Window`/`WindowGroup(id:for:)` scene in `App.swift`, replacing a hand-rolled 137-line
`WindowRegistry` that tracked keyed windows in AppKit. This became viable once `MenuBarExtra`
let AppKit menu code call `openWindow` directly, removing the need for a separate registry to
bridge menu actions into window presentation.

## Consequences

Two things don't come for free under pure SwiftUI scenes and are carried explicitly rather than
assumed away: cross-window bookkeeping such as Dock-worthiness tracking (see `DockWorthyWindow`
in `CONTEXT.md`), and an explicit `NSApp.activate()` call after `openWindow` — this is not a
workaround for a SwiftUI gap, it's Apple's documented cooperative-activation API, required
because `openWindow` deliberately doesn't bring the app to the foreground on its own.
