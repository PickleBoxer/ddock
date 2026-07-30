# App startup

Proactive tool detection and first-run onboarding. Owned by `App/Container.swift`,
`App/OnboardingDisposition.swift`, `Core/Services/ToolDetecting.swift`,
`Core/Services/HomebrewService.swift`, `Core/Services/DockerService.swift`, and
`Features/Onboarding/OnboardingWizardView.swift`. Adapted down from studying
[phpmon](https://github.com/nicoverbruggen/phpmon)'s `Startup`/`Toolchain`/`EnvironmentCheck` —
see `.scratch/app-startup/map.md` for the full design history.

## Detection model

`ToolDetecting` (`Core/Services/ToolDetecting.swift`) is a small protocol —
`func status() async -> ToolStatus` — conformed to by `DDEVService`, `HomebrewService`, and
`DockerService`, so callers can treat all three uniformly. `ToolStatus` is a 3-case enum:

- `.notInstalled` — no binary found.
- `.unreachable` — binary found, but not working. Only `DockerService` ever produces this (CLI
  present, daemon not running) — `DDEVService`/`HomebrewService` only ever report
  `.notInstalled`/`.ready`, since a plain binary either exists or it doesn't.
- `.ready` — installed and working.

## The three services

All three are `final class`, not `struct` — each caches a resolved executable path that must stay
consistent across every holder, which value semantics would fork on copy. Fixed-path-then-`which`-
fallback probing is shared via `ExecutablePathResolver` (`Core/Services/ExecutablePathResolver.swift`)
— each service holds one privately, constructed with its own path list and tool name; see
`docs/ddev.md` for `DDEVService`'s path list. `run()`/`status()` stay separate per service, since
those genuinely differ (see `DockerService` below).

- `HomebrewService` — probes `/opt/homebrew/bin/brew`, `/usr/local/bin/brew`,
  `/opt/local/bin/brew`, then falls back to `/usr/bin/which brew`. Only ever `.notInstalled`/
  `.ready`.
- `DockerService` — probes `/opt/homebrew/bin/docker`, `/usr/local/bin/docker`,
  `/opt/local/bin/docker`, `~/.orbstack/bin/docker`, then falls back to `/usr/bin/which docker`.
  Generic across Docker Desktop, OrbStack, and Colima — not Docker-Desktop-specific (see
  `.scratch/app-startup/research/docker-detection.md`). Caches the resolved **path** only; every
  `status()` call re-runs `docker version` live via that path, so a later call reflects reality if
  the user starts Docker mid-session. Exit code `0` → `.ready`, nonzero → `.unreachable` — the
  reliable signal, since stderr text has changed across CLI versions and each provider defaults to
  a different socket path.

## Adding a new service

A new `ToolDetecting`-conforming service should: default to `@MainActor` isolation like the
existing three, rather than fighting for `nonisolated`/`actor` — `Decodable` conformances on
response types force the same outcome anyway under this project's `InferIsolatedConformances`
setting (see `docs/ddev.md#concurrency`); hold an `ExecutablePathResolver` if it needs path
caching; choose cache-once-forever vs. re-check-live `status()` semantics based on whether
reachability can change mid-session (`DockerService`'s case) or a binary's presence is
effectively immutable for the process lifetime (`DDEVService`/`HomebrewService`'s case); and only
expect to be invoked concurrently (`async let`) from rare or manual call sites — launch-once or an
explicit user action — never a hot/interactive path, since `MainActor` is a single serial executor
and `Process` calls block it regardless of `async let` structure.

## Composition root

`App/Container.swift` is a plain `struct` holding the three service instances
(`ddevService`/`homebrewService`/`dockerService`) plus `windowRegistry` (a `WindowRegistry`
instance — see `docs/architecture.md#entry-point-and-app-shell`). Constructed once in `AppDelegate`
(`private let container = Container()`), injected explicitly wherever a service or window is
needed — `ListModel`, `ProjectDetailModel`, `SettingsView`, `OnboardingWizardView`,
`OnboardingDisposition`. No `.shared`, no service locator. Still doesn't own `ListModel` directly —
`AppDelegate` holds that separately.

## Onboarding disposition

`App/OnboardingDisposition.swift` decides whether the wizard auto-shows at launch — the
DDock-scaled equivalent of phpmon's `Toolchain.onboardingDisposition()`. `AppDelegate` calls
`OnboardingDisposition.shouldShowWizard(container:)` in a fire-and-forget `Task {}` inside
`applicationDidFinishLaunching` — detection never gates the status item, which always appears
regardless of outcome.

- Auto-shows iff **first launch AND at least one service reports `.notInstalled`/`.unreachable`**
  — checked concurrently (`async let` across all three), not sequentially.
- `hasCompletedOnboarding: Bool` persists via `UserDefaults` (one source of truth, matching
  `OpenInService`'s pattern) and is set to `true` after every check, whether or not the wizard
  actually showed — a clean first launch is still a completed first launch. Never auto-resets.
- Only governs the **automatic** trigger. The manual "Check Environment…" button in `SettingsView`
  bypasses this entirely and always shows the wizard.

## Onboarding wizard

`Features/Onboarding/OnboardingWizardView.swift` — a centered 2-step flow, design captured from a
throwaway prototype on branch `prototype/onboarding-wizard-ui`:

- **Step 1** — the three tools' status as a checklist. Rows needing action
  (`.notInstalled`/`.unreachable`) get a tinted background, bolder text, and a prominent
  `Link` button out to the tool's install page; `.ready` rows stay plain.
- **Step 2** — Terminal/Code Editor pickers (`OpenInService`'s existing preferences, just also
  surfaced here) plus a Projects Folder field (`ProjectsPreferences`, below) — rendered as a real
  macOS `Form`/`Section`, explicitly width-constrained and centered rather than stretching to fill
  the window.
- **Never blocks.** "Not now, I'll fix this later" is available on both steps; the window also has
  the native close button every window gets.

Shown via `container.windowRegistry.show(.onboarding, ...)` in `AppDelegate`'s
`showOnboardingWizard()`, same mechanism as the app's other windows — see
`docs/architecture.md#entry-point-and-app-shell`. `WindowRegistry.close(.onboarding)` lets the
wizard's own buttons dismiss it, on top of the native close button.

## Projects folder preference

`Core/Services/ProjectsPreferences.swift` — a plain path string persisted via `UserDefaults`
(`OpenInService`'s exact pattern), picked via `NSOpenPanel` (the native macOS way, not
`.fileImporter`). Not bookmark data — App Sandbox is off and staying off, so bookmark data's usual
benefit (surviving a sandboxed relaunch without re-prompting) doesn't apply. **Inert today** — no
consumer until a future "create a new DDEV project" feature reads it. Editable in both
`SettingsView` and the wizard, matching Terminal/Editor's not-onboarding-only precedent.

## Out of scope (for now)

Considered and deliberately not built as part of this effort — see `.scratch/app-startup/map.md`
for the full reasoning:

- An updater, a global hotkey — excluded from the start.
- A custom `ddock://` URL scheme (phpmon's `InterAppHandler` pattern) — no current consumer.
- `$PATH`-membership checking (phpmon's `PathEntry`) — DDock's services probe fixed absolute
  paths and never need to inspect the user's configured `$PATH`.
- A boot-timeout watchdog (phpmon's `Startup+Timers`) — DDock's startup is fast; revisit only if
  real-world timing ever shows it's needed.
- Auto-fix / remediation commands run on the user's behalf — detect-and-inform (link out) is the
  ceiling.
- Crash reporting.
