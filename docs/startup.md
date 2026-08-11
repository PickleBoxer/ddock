# App startup

Proactive tool detection and first-run onboarding. Owned by `App/Container.swift`,
`App/OnboardingDisposition.swift`, `Core/Services/Toolchain.swift`, `Core/Services/Shell.swift`,
and `Features/Onboarding/OnboardingWizardView.swift`. Adapted down from studying
[phpmon](https://github.com/nicoverbruggen/phpmon)'s `Startup`/`Toolchain`/`EnvironmentCheck` —
see `.scratch/app-startup/map.md` for the original design history, and
`.scratch/app-shell-simplification/` for the later collapse of `ToolDetecting`/`DockerService`/
`HomebrewService` into one `Toolchain` type.

## Detection model

`Toolchain` (`Core/Services/Toolchain.swift`) is one type, not a protocol conformed to by three
classes — `enum Tool { case ddev, docker, homebrew }` and a single `func status(_ tool: Tool)
async -> ToolStatus`, dispatching internally, modeled on
[phpmon's `Toolchain`](https://github.com/nicoverbruggen/phpmon/blob/main/phpmon/Domain/App/Toolchain.swift).
`ToolStatus` is a 3-case enum:

- `.notInstalled` — no binary found.
- `.unreachable` — binary found, but not working. Only `.docker` ever produces this (CLI present,
  daemon not running) — `.ddev`/`.homebrew` only ever report `.notInstalled`/`.ready`, since a
  plain binary either exists or it doesn't.
- `.ready` — installed and working.

`Toolchain` only ever answers "is it there and working" — actually running `ddev` commands is
`DDEVService`'s separate, execution-only surface (see [ddev.md](ddev.md)).

## Path resolution and process execution

`Toolchain` holds three `ExecutablePathResolver` (`Core/Services/ExecutablePathResolver.swift`)
instances, one per tool, each with its own fixed-path list and tool name. `.ddev`'s is injected at
construction, not privately owned — `Container` builds it once (`ExecutablePathResolver.ddev()`)
and shares the same instance with `DDEVService`, so both agree on ddev's resolved path instead of
probing independently; see [ddev.md](ddev.md#locating-the-binary). `.docker`/`.homebrew` stay
privately constructed, since nothing else needs their resolvers:

- `.homebrew` — probes `/opt/homebrew/bin/brew`, `/usr/local/bin/brew`, `/opt/local/bin/brew`,
  then falls back to `Shell.run("/usr/bin/which", ["brew"])`. Only ever `.notInstalled`/`.ready`.
- `.docker` — probes `/opt/homebrew/bin/docker`, `/usr/local/bin/docker`, `/opt/local/bin/docker`,
  `~/.orbstack/bin/docker`, then the same `which` fallback. Generic across Docker Desktop,
  OrbStack, and Colima — not Docker-Desktop-specific (see
  `.scratch/app-startup/research/docker-detection.md`). Caches the resolved **path** only; every
  `status(.docker)` call re-runs `docker version` live via that path (through the shared
  `Shell.run(_:_:)` — `Core/Services/Shell.swift`), so a later call reflects reality if the user
  starts Docker mid-session. Exit code `0` → `.ready`, nonzero → `.unreachable` — the reliable
  signal, since stderr text has changed across CLI versions and each provider defaults to a
  different socket path.

`Shell.run(_:_:)` is the one place that constructs a `Process` at all — `Toolchain`,
`ExecutablePathResolver`'s `which` fallback, and `DDEVService` all call through it rather than
each building their own. See [architecture.md](architecture.md#concurrency) for why it's
`@concurrent`.

## Adding a new tool

A new tool `Toolchain` needs to detect should: add a case to `Toolchain.Tool`, hold a new
`ExecutablePathResolver` for its path list, and add a `switch` case in `status(_:)` choosing
cache-once-forever vs. re-check-live semantics based on whether reachability can change
mid-session (`.docker`'s case) or a binary's presence is effectively immutable for the process
lifetime (`.ddev`/`.homebrew`'s case). Default to `@MainActor` isolation like the rest, rather than
fighting for `nonisolated`/`actor` — `Decodable` conformances on response types force the same
outcome anyway under this project's `InferIsolatedConformances` setting (see
[ddev.md](ddev.md#concurrency)). Only expect to be invoked concurrently (`async let`) from rare or
manual call sites — launch-once or an explicit user action — never a hot/interactive path, since
`MainActor` is a single serial executor and blocking calls occupy it regardless of `async let`
structure (mitigated for genuinely long calls via `@concurrent`, not relevant to detection's fast
calls).

## Composition root

`App/Container.swift` is a plain `struct` holding `ddevService` and `toolchain`. Constructed once
in `AppDelegate` (`let container = Container()`), injected explicitly wherever a service is
needed — `ListModel`, `ProjectDetailModel`, `SettingsView`, `OnboardingWizardView`,
`OnboardingDisposition`, and `DDockApp`'s Scene closures. No `.shared`, no service locator. Still
doesn't own `ListModel` directly — `AppDelegate` holds that separately. Window presentation isn't
`Container`'s concern at all anymore — see [architecture.md](architecture.md#entry-point-and-app-shell)
for the native-Scenes replacement of the old `WindowRegistry`.

## Onboarding disposition

`App/OnboardingDisposition.swift` decides whether the wizard auto-shows at launch — the
DDock-scaled equivalent of phpmon's `Toolchain.onboardingDisposition()`. `AppDelegate` calls
`OnboardingDisposition.shouldShowWizard(container:)` in a fire-and-forget `Task {}` inside
`applicationDidFinishLaunching`, then calls its own captured `openWindow?(id: WindowID.onboarding)`
if needed — detection never gates the menu bar item, which always appears regardless of outcome.

- Auto-shows iff **first launch AND at least one tool reports `.notInstalled`/`.unreachable`** —
  via `Toolchain.checkAll()`, which checks all three concurrently (`async let`), not sequentially.
  `OnboardingWizardView`'s own tool checklist calls the same method.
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

Shown as a singleton `Window("Welcome to DDock", id: WindowID.onboarding)`, declared in `DDockApp`
alongside every other window — see
[architecture.md](architecture.md#entry-point-and-app-shell). Its own `onDismiss` closure calls
`@Environment(\.dismissWindow)`, letting the wizard's own buttons dismiss it on top of the native
close button.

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
- `$PATH`-membership checking (phpmon's `PathEntry`) — `Toolchain` probes fixed absolute paths and
  never needs to inspect the user's configured `$PATH`.
- A boot-timeout watchdog (phpmon's `Startup+Timers`) — DDock's startup is fast; revisit only if
  real-world timing ever shows it's needed.
- Auto-fix / remediation commands run on the user's behalf — detect-and-inform (link out) is the
  ceiling.
- Crash reporting.
