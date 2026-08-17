# UI: theme

DDock's shared visual language. One file, `Core/Theme.swift` — every Scene draws spacing, radii,
color, and type from it instead of inventing its own. See
[architecture.md](architecture.md#core-vs-features-boundary) for why it lives in `Core/`, not a new
`Shared/` folder.

## Theme.swift

`enum Theme`, three nested namespaces, every member a `static let` — no instance, no environment
injection, consumed as a plain lookup (`Theme.Spacing.md`, `Theme.Colors.error`):

- **`Spacing`** / **`Radius`** — a t-shirt-size scale (`xs`/`sm`/`md`/`lg`), reused across every
  view regardless of role. Not a semantic-name-per-role scheme — the same `Theme.Radius.md`
  backs a card corner and a button corner alike.
- **`Colors`** — aliases for system roles already in use (`.success`, `.error`,
  `.cardBackground`), not a custom brand palette. DDock has no brand colors to preserve.
- **`Typography`** — `Font` aliases built only on system text styles (`.title2`, `.body`,
  `.caption`, plus `.badge` for the small monospaced type-abbreviation badges). Never
  `Font.system(size:)` — that breaks Dynamic Type. Semantic system styles that already existed at
  call sites (`.headline`, `.subheadline`, `.footnote`, `.callout`, `.title3`) aren't re-aliased;
  `Theme.Typography` exists to eliminate hard-coded point sizes, not to rename things that were
  already correct.

## Windows

Every Scene in `DDockApp.swift` uses the system default window style — a standard titled window
with its native titlebar and opaque background, not `.hiddenTitleBar` or a translucent
`.containerBackground(_:for: .window)`. An earlier pass tried a Liquid-Glass-style transparent
look across every window (see git history around `feat(ui): adopt Liquid Glass window
backgrounds`); that was reverted in favor of standard macOS window chrome, so the title set on
each `Window(_:id:)`/`WindowGroup` shows natively in the titlebar again.

`extension View { func themedGlass(_:cornerRadius:) }` in `Theme.swift` still exists for floating
controls only (selection pills, badges) — it wraps `.glassEffect(_:in:)` with a `Theme.Radius`
corner by default. `glassEffect` renders a shape anchored *behind* a view with foreground vibrancy
on top, built for compact controls that sit above content, not for skinning a whole window.
`OnboardingWizardView` is the one place that uses it today — Settings moved to a sidebar
`NavigationSplitView` (no more tab-pill selector) and puts no manual glass on its content, matching
this file's "toolbar/chrome only" rule; its sidebar and search field already get native materials
for free from `List(.sidebar)` and `.searchable`.

## Verifying changes

Xcode Previews render translucency/vibrancy flatter than the live app does — there's no real
content behind the Preview canvas to refract. Treat a Preview render as a layout/crash check, not
the final visual word for anything involving `themedGlass`; confirm against the actual running
app.
