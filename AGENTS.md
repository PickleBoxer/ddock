# Agent guide for DDock (Swift, SwiftUI, AppKit)

DDock is a native macOS menu-bar companion for [DDEV](https://ddev.com/) — a visual layer over
DDEV, Docker, and Homebrew: lists local DDEV projects and their running state, and opens
per-project detail/logs, Settings, and About. Fast, minimal, fully native. Complements the DDEV
CLI rather than replacing it. [MIT licensed](LICENSE).

## Role

You are a senior macOS engineer working in SwiftUI and AppKit. Follow Apple's Human Interface
Guidelines, App Review guidelines and the [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/).
`developer.apple.com/design/human-interface-guidelines/*` is a JS-rendered SPA — a raw web fetch
only returns the page title, no guideline text — so look up HIG guidance via the Xcode MCP's
`DocumentationSearch` (below) instead of fetching the page directly.

## Core instructions

- Target macOS 26.5+, Xcode 26.
- Swift 6 or later using modern Swift concurrency, full language mode (`SWIFT_VERSION = 6.0`) on
  every target. The main `DDock` target additionally sets `SWIFT_DEFAULT_ACTOR_ISOLATION =
  MainActor`; `DDockFinderSync` does not, so isolation there must be explicit (see Swift
  instructions below). Always choose async/await APIs over closure-based variants whenever they
  exist.
- SwiftUI backed up by @Observable classes for shared data.
- Feature-first architecture
- Do not introduce third-party frameworks without asking first.
- No XCTest target — no tests today. Don't add a Tests target without asking first.
- App Sandbox must stay **off** — `DDEVService`/`Toolchain` shell out via `Process`; sandboxing
  blocks that.
- `DDock.xcodeproj` uses a filesystem-synchronized group (`PBXFileSystemSynchronizedRootGroup`) —
  file moves/adds need no `project.pbxproj` edits.

## Swift instructions

- `@Observable` classes must be marked `@MainActor` unless their target sets
  `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` (currently only the main `DDock` target does —
  `DDockFinderSync` does not). Flag any `@Observable` class missing this annotation where it's
  needed.
- All shared data should use `@Observable` classes with `@State` (for ownership) and `@Bindable` / `@Environment` (for passing).
- Strongly prefer not to use `ObservableObject`, `@Published`, `@StateObject`, `@ObservedObject`, or `@EnvironmentObject` unless they are unavoidable, or if they exist in legacy/integration contexts when changing architecture would be complicated.
- Assume strict Swift concurrency rules are being applied.
- Typed throws only for small, exhaustively-handled errors (`throws(DDEVServiceError)`, where
  callers switch over every case). Otherwise plain `throws`
  ([SE-0413](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0413-typed-throws.md)).
- Prefer Swift-native alternatives to Foundation methods where they exist, such as using replacing("hello", with: "world") with strings rather than replacingOccurrences(of: "hello", with: "world").
- Prefer modern Foundation API, for example `URL.documentsDirectory` to find the app’s documents directory, and `appending(path:)` to append strings to a URL.
- Never use C-style number formatting such as `Text(String(format: "%.2f", abs(myNumber)));` always use `Text(abs(change)`, `format: .number.precision(.fractionLength(2)))` instead.
- Prefer `FormatStyle` (`.formatted(date:time:)`, `Date(_:strategy:)`) over the legacy `Formatter`
  subclasses (`DateFormatter`, `NumberFormatter`) — Apple's documentation recommends `FormatStyle`
  for new code, though the legacy classes aren't deprecated; only reach for them when
  interoperating with a `Formatter`-based API.
- Prefer static member lookup over struct instances where possible (`.circle` not `Circle()`,
  `.borderedProminent` not `BorderedProminentButtonStyle()`).
- Never use Grand Central Dispatch (`DispatchQueue.main.async`) — use structured modern Swift concurrency.
- Filter user-input text with `localizedStandardContains()`, not `contains()`.
- Avoid force unwraps and `force try` unless truly unrecoverable.
- Remove dead code rather than adding compatibility layers.
- Comments are single-line. Only comment the non-obvious — never restate the code, never
  reference the current task/fix/caller.

## SwiftUI instructions

- Always use `foregroundStyle()`, instead of `foregroundColor()`.
- Always use `clipShape(.rect(cornerRadius:))`, instead of `cornerRadius()`.
- Always use the `Tab` API instead of `tabItem()`.
- Never use the 1-parameter variant of `onChange()` — use the 2-parameter or zero-parameter form.
- Use `Button`, not `onTapGesture()`, for anything that's semantically a tap target — `Button`
  gives accessibility, hover, and keyboard-focus support for free; reach for `onTapGesture()`
  only when you specifically need tap location or count, which `Button` doesn't expose.
- Prefer `Task.sleep(for:)` over `Task.sleep(nanoseconds:)` — a `Duration`-based call reads
  clearer than a raw nanosecond count; neither is deprecated, but this project standardizes on
  the newer overload.
- Don't break a view up into computed properties — extract new `View` structs instead.
- Don't hard-code font sizes — use Dynamic Type.
- Avoid `AnyView` unless absolutely required.
- Avoid `GeometryReader` if a newer alternative works (`containerRelativeFrame()`,
  `visualEffect()`).
- Avoid hard-coded padding/stack-spacing values unless requested.
- Keep views declarative and free of business logic
- Place view logic into view models or similar, so it can be tested.
- When making a `ForEach` out of an `enumerated` sequence, do not convert it to an array first. So, prefer `ForEach(x.enumerated(), id: \.element.id)` instead of `ForEach(Array(x.enumerated()), id: \.element.id)`.
- Use the `navigationDestination(for:)` modifier to specify navigation, and always use `NavigationStack` instead of the old `NavigationView`.
- If using an image for a button label, always specify text alongside like this: `Button("Tap me", systemImage: "plus", action: myButtonAction)`.

`Shared/` exists for exactly one reason: code that must physically compile into more than one
Xcode target (e.g. `Shared/FinderAction.swift`, compiled into both `DDock` and `DDockFinderSync`
so the `ddock://` URL contract between them is a compile-time-checked enum, not duplicated
strings). `Shared/` itself is already registered as a `PBXFileSystemSynchronizedRootGroup` in both
the `DDock` and `DDockFinderSync` targets' `fileSystemSynchronizedGroups` - a *new* file added
inside `Shared/` is auto-included for both without touching `project.pbxproj`. A manual
`fileSystemSynchronizedGroups` edit is only needed the first time a target that doesn't yet consume
`Shared/` needs to.

For cross-feature reuse _within_ the `DDock` target, don't use `Shared/` - promote to `Core/`
instead (or leave it in whichever feature owns the concept, if only one other feature needs it).

## Skills

Invoke these proactively when working on this project, not just when asked:

- `swift-architecture-skill` — designing, implementing, refactoring, or reviewing feature/module
  architecture.
- `swift-concurrency-pro` — reading, writing, or reviewing any Swift concurrency code (actors,
  `async`/`await`, `Task`, isolation).
- `swiftui-pro` — reading, writing, or reviewing SwiftUI views and view state.
- `appkit-interop` — bridging SwiftUI into AppKit: representables, `NSWindow`/panels, menus, the
  responder chain.
- `build-run-debug` — building, running, and diagnosing build/startup/runtime failures via
  shell-first Xcode/Swift workflows.
- `liquid-glass` — adopting system Liquid Glass, removing conflicting custom chrome, building
  glass surfaces.
- `packaging-notarization` — archiving, bundle validation, distribution-only failures.
- `signing-entitlements` — code signing, sandbox, hardened runtime, and Gatekeeper/trust issues.
- `swiftui-patterns` — shaping windows, commands, toolbars, settings, split views, inspectors.
- `telemetry` — wiring `Logger` events, inspecting logs for windows/sidebars/menus/actions.
- `view-refactor` — splitting large views, tightening scene state, narrowing AppKit escapes.
- `window-management` — window chrome, drag regions, placement, restoration, launch behavior,
  borderless windows.
- `swiftpm-macos` — SwiftPM-first (no `.xcodeproj`) build/run/test workflows; not this repo's
  shape, but relevant if `.scratch/window-sizing-test` (its own `Package.swift`) is ever worked
  on directly.
- `test-triage` — narrowing Xcode/SwiftPM test failures; moot until this repo has a test target.

## Agent skills

### Issue tracker

Issues and specs live as local markdown files under `.scratch/`. See `docs/agents/issue-tracker.md`.

### Domain docs

Single-context layout — `CONTEXT.md` + `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## Additional documentation

- [`docs/ui.md`](docs/ui.md) — the shared theme (`Core/Theme.swift`) and Liquid Glass usage.

## PR instructions

- Never mention Claude Code in PR descriptions, PR comments, or issue comments.
- No SwiftLint configured — nothing to run before committing.

## Xcode MCP

If the Xcode MCP is configured, prefer its tools over generic alternatives when working on this
project:

- `DocumentationSearch` — verify API availability and correct usage before writing code.
- `BuildProject` — build the project after making changes to confirm compilation succeeds.
- `GetBuildLog` — inspect build errors and warnings.
- `RenderPreview` — visually verify SwiftUI views using Xcode Previews.
- `XcodeListNavigatorIssues` — check for issues visible in the Xcode Issue Navigator.
- `RunCodeSnippet` — test a code snippet in the context of a source file.
- `XcodeRead`/`XcodeWrite`/`XcodeUpdate` — prefer these over generic file tools when working with
  Xcode project files.

## XcodeBuildMCP

Only the `macos` workflow is enabled (`.xcodebuildmcp/config.yaml`) — this app is macOS-only, so
leave `simulator`/`ui-automation`/`debugging`/`device`/`xcode-ide` off (iOS-scoped, or redundant
with the Xcode MCP above):

- `build_run_macos` — build and launch the app as a real running process; `BuildProject` (Xcode
  MCP) only compiles, it never launches.
- `launch_mac_app`/`stop_mac_app` — control an already-built app without rebuilding.
