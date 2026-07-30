# Open in Terminal / Finder / Editor

Per-project actions to open a project's `approot` in the user's terminal, Finder, or a chosen
code editor. Owned by `Core/Services/OpenInService.swift`; consumed by
`Features/ProjectDetail/ProjectDetailView.swift` (toolbar), `Features/List/ListView.swift` (row
context menu), and `Features/Settings/SettingsView.swift` (editor picker).

## Public surface

`OpenInService` exposes:

- `knownEditors: [CodeEditor]` — the built-in candidate list (name + bundle identifier).
- `installedEditors: [CodeEditor]` — `knownEditors` filtered to those actually installed, via
  `NSWorkspace.shared.urlForApplication(withBundleIdentifier:)`.
- `selectedEditorBundleID: String?` — the persisted preference; the one source of truth for the
  underlying `UserDefaults` key. `SettingsView`'s `Picker` binds a local `@State` mirror to it
  (same pattern as `LaunchAtLoginService`/`isLaunchAtLoginEnabled`), rather than `@AppStorage`
  declared in multiple places.
- `openInFinder(path:)` — `NSWorkspace.shared.open(_:)`, opening the project folder into its own
  contents (not `activateFileViewerSelecting(_:)`, which reveals it selected one level up, inside
  its parent — "Reveal in Finder" semantics, not "open into"). Never fails.
- `openInEditor(path:) throws(OpenInServiceError)` — resolves `selectedEditorBundleID` to a
  launchable URL and opens `path` with it.
- `openInTerminal(path:) throws(OpenInServiceError)` — see below.

## Errors

`OpenInServiceError` has three cases. No silent fallback substitution when an app is missing —
a deliberate choice from the map that shipped this feature:

- `.noDefaultEditor` — no editor chosen yet in Settings.
- `.editorNotFound(name:)` — the chosen editor's bundle identifier no longer resolves (moved or
  uninstalled).
- `.terminalNotFound` — neither the detected terminal nor the Terminal.app fallback resolved to
  an installed app (effectively unreachable in practice — Terminal.app ships on every Mac).

Both `ProjectDetailView` and `ListView` catch these into a local `@State` and surface them with a
plain `.alert`.

## Terminal detection & launch

`NSWorkspace.shared.urlForApplication(toOpen: .shellScript)` (`public.shell-script`) is the
closest real analog macOS has to a "default terminal" — the app registered to open shell
scripts/`.command` files. It's a best-available signal, not a guaranteed reflection of a
deliberate user choice — see `.scratch/open-in-actions/research/terminal-detection.md` for the
research this rests on.

`openInTerminal(path:)` opens the project folder as a document with the detected app via
`NSWorkspace.shared.open(_:withApplicationAt:configuration:)` — the same mechanism `openInEditor`
uses, no AppleScript, no `cd`, no Automation permission needed anywhere in this service:

- **Terminal.app** treats a folder passed to it as a "document" specially: opening it launches a
  new window already `cd`'d into that folder. Undocumented by Apple, but long-established (the
  `open -a Terminal <path>` trick) and confirmed empirically on a real machine — cold-launched
  and already-running, the shell's actual working directory ends up at the target folder, with no
  double-window issue.
- **iTerm2** does the same, but documented: its `Info.plist` declares `CFBundleDocumentTypes` for
  `public.folder`, and its app delegate's `application:openFile:` (confirmed from iTerm2's own
  source, `sources/AppKit/iTermApplicationDelegate.m`) detects a directory path, sets a new
  session's working directory to it, and launches that session via `iTermSessionLauncher` —
  functionally identical to Terminal.app's behavior.
- Any other detected default — or nothing registered — falls back to Terminal.app, the one
  terminal DDock can always reach.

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

## UI touchpoints

- **`ProjectDetailView`** — a `ToolbarItemGroup` with three icon buttons (`terminal`, `folder`,
  `chevron.left.forwardslash.chevron.right`), shown once `detail` has loaded.
- **`ListView`** — the same three actions, same order/copy, as a single `.contextMenu` on each
  `TableRow` (via the explicit-rows `Table(of:columns:rows:)` initializer) — no persistent row
  highlight, consistent with this table having no `selection:` binding (see
  [list.md](list.md#view-states)).
- **`SettingsView`** — a "Code Editor" `Section` with a `Picker` over `installedEditors`,
  disabled with a caption when none are installed. Only installed editors are offered, so a
  previously-chosen editor that's since been uninstalled shows no selection rather than a
  stale/ghost entry.

## Why a Core service, not a Settings-only one

`ProjectDetailView` and `ListView` both need to launch these actions, not just `SettingsView`
where the editor is chosen — per `docs/architecture.md`'s Core/Features split, cross-feature
infrastructure lives in `Core/Services`, not inside one feature. `LaunchAtLoginService` stays a
`Features/Settings`-only concern; this is a distinct service.
