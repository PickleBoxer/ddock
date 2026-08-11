# Open in Terminal / Finder / Editor

Per-project actions to open a project's `approot` in the user's terminal, Finder, or a chosen
code editor. Owned by `Core/Services/OpenInService.swift`; consumed by
`Features/ProjectDetail/ProjectDetailView.swift` (toolbar), `Features/List/ListView.swift` (row
context menu), and `Features/Settings/SettingsView.swift` (editor and terminal pickers).

## Public surface

`OpenInService` exposes, for both the editor and terminal candidate lists (`KnownApp` — bundle
identifier + display name — is the shared shape for both):

- `knownEditors`/`knownTerminals: [KnownApp]` — the built-in candidate lists.
- `installedEditors`/`installedTerminals: [KnownApp]` — filtered to those actually installed, via
  `NSWorkspace.shared.urlForApplication(withBundleIdentifier:)`.
- `selectedEditorBundleID`/`selectedTerminalBundleID: String?` — the persisted preferences; the
  one source of truth for the underlying `UserDefaults` keys. `SettingsView`'s `Picker`s bind
  local `@State` mirrors to them (same pattern as `LaunchAtLoginService`/`isLaunchAtLoginEnabled`),
  rather than `@AppStorage` declared in multiple places. Unlike the editor, `nil` for the terminal
  is a meaningful, intentional "Automatic" state, not just unset/stale — `openInTerminal(path:)`
  falls back to auto-detection rather than erroring.
- `openInFinder(path:)` — `NSWorkspace.shared.open(_:)`, opening the project folder into its own
  contents (not `activateFileViewerSelecting(_:)`, which reveals it selected one level up, inside
  its parent — "Reveal in Finder" semantics, not "open into"). Never fails.
- `openInEditor(path:) throws(OpenInServiceError)` — resolves `selectedEditorBundleID` to a
  launchable URL and opens `path` with it.
- `openInTerminal(path:) throws(OpenInServiceError)` — see below.
- `openInTerminal(runningCommand:at:) throws(OpenInServiceError)` — same terminal resolution as
  `openInTerminal(path:)`, but the new window/session also runs `command`, not just `cd`s. Used by
  `ListView`'s Add Project button to run `ddev config` in a freshly chosen folder (see
  [list.md](list.md#wiring)). No AppleScript, no Automation permission - each terminal gets its own
  permission-free mechanism, since none share one: a self-deleting temp `.command` script for
  Terminal.app (no CLI flag or URL scheme exists for it), iTerm2's `iterm2://command` URL scheme,
  Ghostty's `-e` flag via `open -na`, and a generated Warp Launch Configuration
  (`~/.warp/launch_configurations/`) opened via `warp://launch/<name>`.
- `openInBrowser(urlString:)` — `NSWorkspace.shared.open(_:)` on the project's `primaryURL`.
  Never throws: an unparseable URL is a silent no-op, since callers only offer this action when
  `primaryURL` is present (see Launch in browser below). Never shells out to `ddev launch` itself
  — see `.scratch/ddev-lifecycle-actions/research/command-catalog-gap-analysis.md` for why that
  command's own default behavior is just opening this same already-decoded URL.

## Errors

`OpenInServiceError` has four cases. No silent fallback substitution when an app is missing — a
deliberate choice from the map that shipped this feature:

- `.noDefaultEditor` — no editor chosen yet in Settings.
- `.editorNotFound(name:)` — the chosen editor's bundle identifier no longer resolves (moved or
  uninstalled).
- `.selectedTerminalNotFound(name:)` — same, for an explicitly-chosen ("not Automatic") terminal.
- `.terminalNotFound` — neither the detected/chosen terminal nor the Terminal.app fallback
  resolved to an installed app (effectively unreachable in practice — Terminal.app ships on
  every Mac).

Both `ProjectDetailView` and `ListView` catch these into a local `@State` and surface them with a
plain `.alert`.

## Terminal detection & launch

`openInTerminal(path:)` opens the project folder as a document with the resolved terminal via
`NSWorkspace.shared.open(_:withApplicationAt:configuration:)` — the same mechanism `openInEditor`
uses, no AppleScript, no `cd`, no Automation permission needed anywhere in this service.
`resolveTerminalURL()` picks which app:

1. **An explicit `selectedTerminalBundleID` always wins**, same precedence as the editor.
2. Otherwise, **auto-detect**: `NSWorkspace.shared.urlForApplication(toOpen: .shellScript)`
   (`public.shell-script`) is the closest real analog macOS has to a "default terminal" — the app
   registered to open shell scripts/`.command` files. It's a best-available signal, not a
   guaranteed reflection of deliberate user choice — see
   `.scratch/open-in-actions/research/terminal-detection.md`. The detected app is only trusted
   when it's one of `knownTerminals`; anything else falls back to Terminal.app, the one terminal
   DDock can always reach.

`knownTerminals` is deliberately narrow — only apps confirmed (or, for closed-source Warp,
strongly evidenced from its own docs) to honor a folder document by `cd`'ing a new
window/session into it:

- **Terminal.app** — undocumented by Apple, but long-established (the `open -a Terminal <path>`
  trick) and confirmed empirically on a real machine, cold-launched and already-running.
- **iTerm2** — documented: its `Info.plist` declares `CFBundleDocumentTypes` for `public.folder`,
  and its app delegate's `application:openFile:` (confirmed from iTerm2's own source,
  `sources/AppKit/iTermApplicationDelegate.m`) sets a new session's working directory to a
  passed-in directory.
- **Ghostty** — confirmed empirically on this machine: its `Info.plist` declares a "Folders"
  document type (`LSItemContentTypes = public.directory`), and opening a folder with it (already
  running) produced a new session whose `cwd` was exactly that folder (verified via `lsof` on the
  spawned shell process).
- **Warp** (`dev.warp.Warp-Stable`) — closed source, so the mechanism can't be inspected
  directly, but Warp's own docs state dragging a folder onto its Dock icon opens a new tab there
  — the same underlying `NSApplicationDelegate` document-open path this service uses.
- **Alacritty and WezTerm are deliberately excluded** — confirmed from their own source that
  neither supports this at all. Alacritty's `Info.plist` has no `CFBundleDocumentTypes` and no
  `application:openFile:` implementation anywhere in the codebase. WezTerm's `Info.plist` does
  declare folder support, but its handler pipes the path into the new pane's shell as a *script
  to execute* (`cwd = None`), not as a working directory — a folder there just fails to execute.
  Supporting either would need a different mechanism entirely (both have CLI flags like
  `--working-directory`/`--cwd`, which would mean shelling out via `Process` with launch
  arguments — a second, separate launch mechanism, not attempted here).

## Editor detection & launch

`knownEditors` is a fixed list of bundle identifiers researched against each vendor's own
docs/repo — see `.scratch/open-in-actions/research/editor-bundle-ids.md`. Two flagged risks
carried over from that research:

- BBEdit's Mac App Store build's bundle identifier vs. `com.barebones.bbedit` is unconfirmed.
- Cursor's bundle ID (`com.todesktop.230313mzl4w4u92`) is a frozen artifact of a discontinued
  third-party build tool — the highest-risk entry for silent breakage if Cursor changes build
  tooling again.

`openInEditor(path:)` resolves the selected bundle ID to a URL via
`NSWorkspace.shared.urlForApplication(withBundleIdentifier:)`, then opens `path` as a document
with that app via `NSWorkspace.shared.open(_:withApplicationAt:configuration:)` — the same
mechanism as the `open -a <App> <path>` CLI convention, without shelling out.

## Launch in browser

`openInBrowser(urlString:)` opens a project's `primaryURL` directly — a fourth action in this same
group, not a lifecycle action (see [list.md](list.md#lifecycle-actions) and
[project-detail.md](project-detail.md#lifecycle-actions) for start/stop/restart). Gated on
`isRunning` in both UI touchpoints below, with no auto-start: unlike `ddev launch` itself, DDock's
version never starts a stopped project first — it's just hidden until the project is already
running, avoiding both a broken "can't connect" browser tab and dragging this otherwise-instant
action into start's async/loading-state machinery.

## UI touchpoints

- **`ProjectDetailView`** — a `ToolbarItemGroup` with up to four icon buttons: Launch in Browser
  (`safari`, only when running and `primaryURL` is present), then Open in Terminal/Finder/Editor
  (`terminal`, `folder`, `chevron.left.forwardslash.chevron.right`), shown once `detail` has
  loaded.
- **`ListView`** — the same three Open-in actions (not Launch in Browser), plus Project Info, as
  icon-only buttons in a trailing "Actions" `TableColumn` (`rowActions(for:)`) - visible without a
  right-click. The full set, including Launch in Browser and the lifecycle actions, is still also
  a `.contextMenu` on each `TableRow` (via the explicit-rows `Table(of:columns:rows:)`
  initializer) - see [list.md](list.md#loaded).
- **`SettingsView`** — a "Code Editor" `Section` with a `Picker` over `installedEditors`,
  disabled with a caption when none are installed (only installed editors are offered, so a
  previously-chosen editor that's since been uninstalled shows no selection rather than a
  stale/ghost entry); and a "Terminal" `Section` with a `Picker` over `installedTerminals` plus a
  leading "Automatic" option (never disabled — Terminal.app is always at least one option).

## Why a Core service, not a Settings-only one

`ProjectDetailView` and `ListView` both need to launch these actions, not just `SettingsView`
where the editor is chosen — per `docs/architecture.md`'s Core/Features split, cross-feature
infrastructure lives in `Core/Services`, not inside one feature. `LaunchAtLoginService` stays a
`Features/Settings`-only concern; this is a distinct service.
