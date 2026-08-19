# DDock

DDock is a native macOS menu-bar companion for DDEV — a visual layer over DDEV, Docker, and
Homebrew. Its domain is tool orchestration: detecting host tools, running their commands, and
caching/refreshing what they report.

## Language

### Tool integration

**Toolchain**:
The class that unifies tool-status checks for `ddev`/`docker`/`homebrew` behind one
`status(_:)` entry point.

**ExecutablePathResolver**:
Shared fixed-path-then-`which` binary detection, reused by every tool (`ddev`, `docker`,
`homebrew`, `ngrok`, `cloudflared`) that needs to locate a host-installed CLI.

**ToolStatus**:
The three-state result of a tool check — `.notInstalled` / `.unreachable` / `.ready` — kept
distinct from a plain `Bool` so "installed but daemon down" (Docker) is distinguishable from
"not installed at all."

**Shell**:
The shared low-level `Process`-execution type used by every tool service — no `Real*`/protocol
split, no per-service duplication of exit-code checking or stderr trimming.

**UserEnvironment**:
Resolves the `PATH` the user's login shell would actually see (`.zshrc`/`.zprofile`, etc.) by
spawning that shell once, rather than guessing from a fixed list of install locations. The one
deliberate `.shared` singleton in the codebase — see ADR-0003.

**approot**:
DDEV's own field name for a project's root directory on disk, decoded as-is from `ddev list -j`
/`ddev describe`. DDock's canonical path source for Terminal/Finder/Editor-launch actions.

**Share provider**:
ngrok or Cloudflared — the pluggable tunnel backend for DDEV's "Share via Tunnel" action,
configurable globally and per-project, mirroring DDEV's own `share_default_provider` scoping.

### Data & caching

**Loadable**:
The base single-value stale-while-revalidate fetch-state wrapper.

**KeyedLoadable**:
A `Loadable` per key, created lazily. What every per-project cache in `ProjectStore`/
`AddonStore` actually uses (project detail, snapshots, Xdebug status, share-provider state) —
not `Loadable` directly.

**OperationTracker**:
The generic per-operation-ID busy-tracking type behind every async DDEV action's spinner/
disabled-state (start/stop/restart, snapshots, add-on install). One `OperationTracker`, several
feature-specific operation-ID types (`DatabaseOperationID`, `MaintenanceOperationID`,
`AddonOperationID`).

### App shell

**Container**:
DDock's composition root — a plain `struct`, constructed once in `AppDelegate` and injected
explicitly rather than through a `.shared` singleton.

**Dock-worthy (window)**:
A per-window-kind property distinguishing windows that flip `NSApp.activationPolicy` between
`.regular`/`.accessory` (Project List, Project Detail) from menu-bar-only utility panels that
never do (About, Settings, Onboarding).

**Watched project roots**:
The Settings-configured list of folders the Finder Sync Extension monitors.

**OpenInActionSet**:
The shared definition of DDock's "open in X" actions (Terminal, Finder, Editor, Launch in
Browser, Share via Tunnel), rendered identically across every call site (list row, menu-bar
panel, Project Detail toolbar).

### Naming convention

**Store vs. State**:
`*Store` names raw persisted storage; `*State` names its `@Observable` binding mirror (e.g.
`ProjectFoldersStore`/`ProjectFoldersState`). One exception: `GlobalConfigState` has no matching
`*Store` — its backing storage is DDEV's own `ddev config global`, not a DDock-owned
persistence layer.
