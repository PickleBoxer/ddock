# List, Detail, and add-ons stay command-sourced; file reads are scoped to the Project Config page

Project List, Project Detail, and add-ons (both catalog and installed) all read through `ddev`
commands (`list -j`/`describe -j`/`add-on list -j`/`add-on list --installed -j`), never through
DDEV's own files, and global configuration keeps reading through `ddev config global -j` exactly
as before this effort started — confirmed live to be a genuine, side-effect-free read
(`global_config.yaml`'s hash was unchanged before/after calling it). Project-level configuration is
different: `ddev config -j`, confirmed live, is *not* a safe read — invoking it (even with no
flags) printed `"You are reconfiguring the project... The existing configuration will be updated
and replaced"` and re-derives the whole config from scratch. There is no command that safely reads
back a project's full declared configuration. `describe -j` safely covers a meaningful subset
(confirmed by repeated use with no side effects); everything else DDock reads directly from
`<approot>/.ddev/config.yaml`, scoped specifically to the new Project Config page (which also
absorbs the pre-existing `share_default_provider` picker — `describe -j` was already confirmed to
omit that field, and `ddev config -j` can't safely stand in for reading it either).

## Considered options

- **Read declared configuration (type, docroot, PHP version, database engine, etc.) from files for
  List/Detail, overlaying only live state from commands** — this was the initial direction for this
  effort, on the theory that most of that data doesn't change often and re-deriving it from a
  command on every launch/activation is wasted work. Rejected: `ddev` commands can be run directly
  in a Terminal, entirely outside DDock's knowledge, at any time DDock is running. A command call
  always reports live truth when invoked; a cached file read has no way to know a Terminal-run
  change happened, and would require either a new invalidation mechanism (filesystem watching) or
  accepting a staleness window that commands don't have. The speed benefit wasn't worth
  reintroducing that class of bug. If this gets reconsidered later, that's the trade-off to weigh
  again — don't assume it wasn't considered.
- **Filesystem watching (FSEvents) to keep a file-based cache fresh even without an activation
  event** — rejected for now as a real scope increase (a new long-lived subsystem) beyond what
  activation-refresh (ADR-0007) already buys for free, given commands are the source of truth
  either way.

## Consequences

- A project is represented by one accumulating value with optional fields filled in by two
  disjoint waves (`list`, then lazily `describe`), replacing the previous two separate decoded
  types (`DDEVProject`/`DDEVProjectDetail`) and the `DDEVProjectSummary` protocol that existed only
  to unify them.
- DDock never needs to resolve DDEV's global directory (`$DDEV_XDG_CONFIG_HOME/ddev` /
  `$HOME/.ddev`) at all — the one surviving file read uses an `approot` already known from a prior
  `list`/`describe` call, not the global directory.
- The existing launch/activation refresh cadence (ADR-0007) is what keeps DDock from showing stale
  data after a Terminal-run `ddev` command, as a natural consequence of staying command-sourced —
  no separate invalidation logic was needed to solve that.
- The Project Config page deliberately covers a curated subset of `ddev config`'s full flag
  surface (docroot, PHP version, database, hostnames, Composer/corepack settings, web environment,
  upload dirs, share provider, and a handful more — see `CONTEXT.md`), not every flag it exposes.
  Advanced/rare flags (image overrides, working-directory overrides, host-bound ports, timezone,
  project renaming, and others) stay Terminal/`ddev config`-wizard-only, matching the app's
  existing philosophy of complementing the CLI rather than reproducing every flag as a GUI
  control.

## Related

Doesn't contradict ADR-0004 (tool services share path resolution, not command execution) — this
decision keeps `DDEV`'s reads exactly where ADR-0004 already put them.
