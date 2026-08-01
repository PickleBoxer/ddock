# UI: theme and Liquid Glass

DDock's shared visual language. One file, `Core/Theme.swift` — every Scene draws spacing, radii,
color, and type from it instead of inventing its own. See
[architecture.md](architecture.md#core-vs-features-boundary) for why it lives in `Core/`, not a new
`Shared/` folder.

## Theme.swift

`enum Theme`, five nested namespaces, every member a `static let` — no instance, no environment
injection, consumed as a plain lookup (`Theme.Spacing.md`, `Theme.Colors.error`):

- **`Spacing`** / **`Radius`** — a t-shirt-size scale (`xs`/`sm`/`md`/`lg`), reused across every
  view regardless of role. Not a semantic-name-per-role scheme — the same `Theme.Radius.md`
  backs a card corner and a button corner alike.
- **`Colors`** — aliases for system roles already in use (`.success`, `.error`,
  `.cardBackground`), not a custom brand palette. DDock has no brand colors to preserve, and
  Liquid Glass wants system color showing through it, not an app-specific tint layered on top.
- **`Typography`** — `Font` aliases built only on system text styles (`.title2`, `.body`,
  `.caption`, plus `.badge` for the small monospaced type-abbreviation badges). Never
  `Font.system(size:)` — that breaks Dynamic Type. Semantic system styles that already existed at
  call sites (`.headline`, `.subheadline`, `.footnote`, `.callout`, `.title3`) aren't re-aliased;
  `Theme.Typography` exists to eliminate hard-coded point sizes, not to rename things that were
  already correct.
- **`Materials`** — one member, `window` (`Material.ultraThin`), the single window-background
  material every Scene sets via `.containerBackground(_:for: .window)`. Kept this transparent —
  closer to Control Center/Spotlight than a standard window — per a live back-and-forth on how
  see-through the app should read; retune here if that judgment changes later.

## Liquid Glass

Two distinct mechanisms, not one — conflating them was an earlier mistake in this file (both used
to route through `themedGlass()`; corrected once it became clear they don't produce the same
result):

- **Whole-window backgrounds** use `.containerBackground(Theme.Materials.window, for: .window)`,
  never `themedGlass()`. `containerBackground(_:for:)` sets the actual `NSWindow` background — the
  same mechanism system chrome (bars, sidebars) uses, including automatic dimming on deactivation.
  Every Scene's root view sets this: About, Settings, Project List, Project Detail, Project Logs,
  and the menu-bar panel (`ProjectsStatusView`).
- **Floating controls** (selection pills, badges) use `extension View { func themedGlass(_:cornerRadius:) }`,
  which wraps `.glassEffect(_:in:)` with a `Theme.Radius` corner by default. `glassEffect` renders a
  shape anchored *behind* a view with foreground vibrancy on top — built for compact controls that
  sit above content, not for skinning an entire window. Applying it at `cornerRadius: 0` across a
  whole window (the old approach) leaves the window itself opaque underneath a glass-styled layer,
  which is why it never matched the transparency of Apple's own menu-bar-style panels. Settings'
  selected-tab pill (`.themedGlass(.regular.tint(.accentColor))`) is the one legitimate use left.

Every Scene in `DDockApp.swift` sets `.windowStyle(.hiddenTitleBar)` — Project Detail and Project
Logs were the two stragglers still on the default titled-window style, which is why their header
looked different from the rest until that was added. `.hiddenTitleBar` drops the title text along
with the titlebar backing, so Project Logs grew its own in-content project-name header (matching
Project Detail's existing one) to keep that identifying text visible now that the titlebar no
longer shows it.

Native chrome (toolbars, and reportedly `NavigationSplitView` sidebars) picks up Liquid Glass
automatically on macOS 26 — Project Detail and Project Logs' toolbars need no explicit call of
their own; only their body content sets `.containerBackground(_:for: .window)` so the toolbar and
body read as one continuous material instead of two different ones stitched together.
`MenuBarExtra(.window)` is Apple's one undocumented case for Liquid Glass (no official guidance
either way) — `containerBackground(_:for:.window)`'s doc only mentions `Window`/`WindowGroup`
explicitly, so its use on the menu-bar panel was verified against the live app rather than assumed
safe. See `.scratch/theme-liquid-glass/research/01-liquid-glass-api-research.md` for what's
confirmed vs. what's only forum-reported.

## Verifying changes

Xcode Previews render glass flatter than the live app does — there's no real content behind the
Preview canvas for it to refract, so a tinted or plain glass surface can look closer to an opaque
fill than it will on a real desktop. Treat a Preview render as a layout/crash check, not the final
visual word; confirm materiality changes against the actual running app.
