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

### DDEV data sourcing

**Declared configuration**:
The values DDEV persists to disk, reflecting what the user has configured rather than what's
currently running. List, Project Detail, add-ons (catalog and installed), and global settings are
all sourced through commands, never files — commands are the only source guaranteed to reflect a
change made outside DDock's knowledge, such as `ddev` commands run directly in a Terminal while
DDock is running. A cached file read has no way to know that happened; a command call always
reports live truth when it's actually invoked. This makes the existing launch/activation refresh
cadence (ADR-0007) double as the mechanism that keeps DDock from showing stale data after
Terminal-side changes, with no separate invalidation logic needed. See ADR-0010.

DDock reads a declared-configuration value directly from disk in exactly one situation: when a
command has no way to read back what's actually set, only a way to set it. That situation is
narrower than it might sound, and the boundary is empirically confirmed, not assumed: `ddev config
global -j` is a genuine, side-effect-free read (confirmed live — `global_config.yaml`'s hash was
unchanged before/after calling it), so global settings stay fully command-sourced. `ddev config
-j` at the *project* level is not safe the same way — invoking it (confirmed live, even with no
flags at all) printed `"You are reconfiguring the project... The existing configuration will be
updated and replaced"` and re-derives the whole config from scratch. There is no command that
safely reads back a project's full declared configuration. `describe -j` covers a meaningful
subset of it safely (confirmed by repeated use with no side effects), but the rest — anything
`describe` doesn't expose, `share_default_provider` among them — has no command-based read at
all. That's what the **Project Config page** (see below) exists for.

A file read of this kind uses an `approot` already known from a prior `list`/`describe` call — it
does not need DDock to resolve DDEV's global directory at all.

**Project Config page**:
A per-project settings surface, replacing the earlier narrow `share_default_provider` picker,
scoped to a curated subset of `ddev config`'s full flag surface rather than every flag it exposes.
Reads split by source and are both forced fresh every time the page opens (never a launch-scoped
snapshot, matching the "edit surfaces read fresh" principle applied everywhere else):
- **Describe-sourced** fields — ones `describe -j` already covers safely: project type, docroot,
  PHP version, webserver type, database engine/version, Xdebug enabled, performance mode, XHProf
  mode, fail-on-hook-fail, Node.js version.
- **File-sourced** fields — declared values with no safe command-based read at all, confirmed
  absent from `describe -j`'s output: additional hostnames/FQDNs, use-DNS-when-possible, Composer
  version/root, corepack enable, web environment variables, upload dirs, share default provider.

Deliberately excludes DDEV's more advanced/rare `ddev config` flags (build/image overrides,
working-directory overrides, host-bound ports, timezone, project renaming, and others) — those
stay Terminal/`ddev config`-wizard-only, matching the app's existing philosophy of complementing
the CLI rather than reproducing every flag as a GUI control. Every field's write, regardless of
source, goes through `ddev config --flag=value` (confirmed surgical and safe, unlike the bare `-j`
invocation used only for reading).

**Completion-sourced values**:
The valid-value set for a constrained Global Settings or Project Config field, obtained by
invoking `ddev __complete config [global] --<flag>=` — DDEV's own (undocumented) shell-completion
introspection command — against the user's installed `ddev` binary, rather than mirrored from docs
or a network source. Falls back to a small hardcoded list, captured once at implementation time,
if the call errors or returns something unparseable. See ADR-0014.
_Avoid_: hardcoded enum, static version list (only true of the fallback, not the primary source)

**Project-root boundary**:
The constraint applied to every path-valued Project Config field (docroot, Composer root, upload
dirs): a folder picker rooted at the project directory, with the chosen path validated as a
descendant of it after selection. No path-valued field accepts a manually typed path. See
ADR-0014.

**Live state**:
Anything that reflects what's actually running right now rather than what's configured: container/
service status, mutagen sync state, router state, resolved URLs, Xdebug's actual runtime toggle.
Sourced through a command, same as the rest of declared configuration outside the Project Config
page — the distinction between "declared" and "live" is about what a field *means*, not about
where DDock reads it from. Xdebug is
the clearest example of why the meaning-level split still matters despite sharing one name: the
declared value means "will be enabled at next start," the live value means "is it actually on
right now" — DDEV's own `describe` output for the declared field has been observed to go stale
right after toggling, so the two stay genuinely distinct pieces of data, never collapsed into one.

**Project Summary**:
A project's identity, represented by one accumulating value per project rather than today's two
separate decoded types (`DDEVProject` from `list`, `DDEVProjectDetail` from `describe`) unified by
a shared protocol — the two remaining sources are disjoint by design (a field belongs to whichever
of `list`/`describe` actually reports it, never both), so there's no need for two shapes plus a
protocol to paper over having them:
1. **List wave** — one `ddev list -j` call covering every project at once: identity (`name`,
   `approot`, `type`, `docroot`), `status`, mutagen enabled/status, router/router_disabled, the
   primary/http/https URLs, Mailpit/XHGui URLs, `shortroot`, `nodejs_version`. Refetched on the
   same launch/activation cadence as today (ADR-0007), never per-project.
2. **Describe wave** — `ddev describe <project> -j`, fetched lazily only for a project actually
   opened in Project Detail (mirrors today's on-demand detail fetch): PHP version, database
   engine/version/connection info, webserver type, configured and live Xdebug, hostnames,
   effective (merged) router ports, live router/service/SSH-agent status, live XHGui status,
   effective performance mode, and anything else `list` doesn't already cover.

A global configuration write (Settings) also triggers a List-wave refresh across every project,
even though the List wave otherwise only refreshes on launch/activation (ADR-0007) — global
router/port settings feed into every project's List-wave URLs, so a global write would otherwise
leave every other project showing stale computed URLs until the next activation.

**Add-on catalog**:
The full set of add-ons available to install, regardless of project. Not file-backed in any usable
sense — DDEV caches it locally in an undocumented binary format meant only for its own internal
use — so the catalog is always sourced through a command. Fetched once per app session, on the
first Add-on Manager open, and reused across every later Add-on Manager open regardless of which
project's — it's identical data either way, so there's no reason to repeat an expensive,
possibly network-backed command call just because a different project's manager opened.

**Installed add-ons**:
The add-ons actually present in a given project. Command-sourced (`ddev add-on list --installed
-j`), same as everything else in this section — not the per-project manifest file
(`.ddev/addon-metadata/<name>/manifest.yaml`) considered during domain modeling, for the same
Terminal-staleness reason declared configuration stays command-sourced.

### Multi-version support

**DDEV version**:
The installed `ddev` binary's reported version — there's no file for this, only `ddev version`
reports it. Resolved once per launch and cached for the session, the same rationale as
`UserEnvironment.shared` (ADR-0003): worth spawning a process for once, not worth repeating.

**DDEV version strategy**:
The seam isolating everything that could differ between DDEV releases — primarily which command
arguments to construct, plus how to interpret the Project Config page's file-sourced fields — behind
one type per supported version (or version range), so a future release changing either surface
becomes a new conformance rather than edits scattered through existing decode/command code.
Exactly one conformance exists today, covering the currently-documented DDEV version. Deliberately
*not* extended to `-j` command output decoding in general — that's DDEV's own documented, versioned
public contract and already tolerates additive change via plain optional-field decoding; the
strategy seam exists for the undocumented surfaces (`config.yaml`'s schema, argument shape), not
the stable one. Falling outside every known
conformance's version range isn't a distinct failure mode — DDock falls back to the closest known
strategy and proceeds optimistically, with no separate warning; if that version's shape has
actually diverged, it surfaces as an ordinary decode or command failure at the point of use, not as
a dedicated "unsupported version" state.

### Operation locking

**Project operation lock**:
One lock per project covering every mutating action on it (start/stop/restart, snapshot ops,
Xdebug/XHGui, delete, add-on install/remove, per-project config writes) — not split by action kind
the way today's separate lifecycle/database/maintenance/add-on trackers are. A second mutating
action requested for a project while one is already in flight is rejected outright, not queued,
and that rejection is surfaced to the user as a visible error rather than silently dropped — even
though the triggering UI controls are also expected to already be disabled whenever a project is
locked, so hitting the rejection in practice should be rare. Read-only fetches never acquire this
lock and are never blocked by it — a project's data can always be viewed while a mutation against
it is running.

**System-wide operation**:
A mutating action with no single project as its target: `poweroff`, `clean --all`,
`delete-all-images`, global config writes. Mutually exclusive with every Project operation lock in
either direction — a system-wide operation can't start while any project holds its lock, and no
project can acquire its lock while a system-wide operation is in flight.

### Data & caching

**Loadable**:
The base single-value stale-while-revalidate fetch-state wrapper.

**KeyedLoadable**:
A `Loadable` per key, created lazily. Historically what every per-project cache in `ProjectStore`
used separately (detail, snapshots, Xdebug status) — `ProjectStore` now holds a single
`[DDEVProjectRecord.ID: ProjectEntry]` dictionary instead, so a project's detail, snapshots, and
live Xdebug status are fields on one entry rather than siblings across separate keyed caches that
could, in principle, disagree about the same project. The Project Config page's fields (including
`share_default_provider`, absorbed into it) are deliberately *not* part of this dictionary at all —
they're read fresh only while that page is open, never cached alongside the rest of a project's
state (see Project Config page above). `AddonStore`'s installed-add-ons cache stays its own
`KeyedLoadable`, since it's a genuinely separate concern (add-ons, not project state).

**OperationTracker**:
The generic per-operation-ID busy-tracking type behind an async action's spinner/disabled-state.
Replaced by the Project operation lock (below) everywhere that lock now covers — every mutating
project/system-wide action reads `currentOperation(for:)`/`isLocked(_:)` directly off the lock for
spinner targeting, no `OperationTracker` involved — except one read-only survivor,
`ProjectStore`'s own `diagnosticsTracker`, which was never a lock candidate in the first place
(read-only fetches never participate in either lock, ADR-0011). See ADR-0011 for the full
reasoning behind which types this removed (`DatabaseOperationID`, `MaintenanceOperationID`,
`AddonOperationID`, and the combo-spanning special cases built on top of them).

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
persistence layer. `ProjectConfigState`/`GlobalConfigState` are a further exception to "mirror":
they hold a **Draft** (below), which by design is allowed to diverge from disk until Save
commits it — see ADR-0013.

**Draft**:
The in-memory edited values shown on the global Settings surface or the Project Config page,
held in `ProjectConfigState`/`GlobalConfigState` until the user clicks Save. May diverge from the
last-loaded snapshot of what `ddev config`/`ddev config global` actually has on disk — unlike the
rest of DDock's declared configuration, which is never allowed to diverge from a command-sourced
read (see Declared configuration, above). Save sends only the fields that differ from the
snapshot, as flags on one batched `ddev config`/`ddev config global` invocation; every field is
then reloaded fresh from source regardless of whether that invocation succeeded, discarding the
Draft either way. See ADR-0013.
