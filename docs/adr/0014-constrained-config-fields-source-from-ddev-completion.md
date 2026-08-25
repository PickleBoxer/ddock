# Constrained Config fields validate against `ddev __complete`, not docs or network APIs

Global Settings and Project Config have several fields (PHP version, database engine/version,
project type, Node.js/Composer version, plus the always-picker-backed webserver type/performance
mode/XHProf mode) where DDEV documents, or effectively enforces, a bounded set of valid values —
yet today's `TextField`s accept anything. `ddev config`/`ddev config global` themselves perform no
client-side validation on write: confirmed live, `ddev config --php-version=99.9` and
`--database=postgres:999` are both accepted silently, and an invalid value only surfaces much
later, at `ddev start`, against error text that isn't a stable contract worth parsing.

Every enumerable field now sources its valid values by shelling out to `ddev __complete config
[global] --<flag>=` — cobra's hidden shell-completion introspection command — against the user's
already-required, already-installed `ddev` binary. This is synchronous, local, involves no
network, and is guaranteed to match exactly what that installed version will accept: confirmed
empirically to diverge from both DDEV's own docs and Docker Hub's image tags (installed v1.25.2's
`--database=` completion excludes `mariadb:12.3`/`5.5` and `mysql:9.7`, values that appear in one
or the other but not in what this binary actually validates against). A small hardcoded list,
captured once during this investigation, is the fallback if the call errors, returns nothing, or
returns something unparseable — handled the same permissive way as the existing DDEV version
strategy seam (ADR-0012): fall back to the closest known answer and proceed, rather than a
dedicated "unsupported" state.

Path-valued fields (docroot, Composer root, upload dirs) get different treatment since their valid
values aren't enumerable at all: a folder picker rooted at the project directory, the result
validated as a descendant of the project root after selection, no manually typed path accepted.
Fields with a format but no enumerable set (additional hostnames/FQDNs, web environment entries,
project TLD, the four global router/Mailpit ports) stay text entry, gaining per-field/per-row
format or range validation instead. Any invalid entry, of either kind, disables Save outright (per
ADR-0013's batched-Save model) rather than allowing a save with a warning attached.

`working_dir` was considered and dropped from this work's scope: `CONTEXT.md`'s Project Config
page entry already names working-directory overrides as a deliberate exclusion, alongside
build/image overrides and host-bound ports, and nothing here motivated reopening that boundary.

## Considered options

- Mirror DDEV's published docs into a hardcoded static list per field — rejected: the docs already
  lag the binary (mysql tops out at 8.4 in docs; the installed binary's own completion offers
  9.7), so a hardcoded mirror would drift immediately and reintroduce the exact "DDock could have
  prevented this error" problem this work exists to fix.
- Query Docker Hub's registry API for discrete per-version image tags — rejected: works for
  mariadb/mysql (`ddev/ddev-dbserver-<engine>-<version>` repos exist) but not postgres (zero
  matching repos), and it's a needless network dependency for data the installed binary already
  knows about itself.
- Use official upstream APIs (nodejs.org's release index, getcomposer.org's versions endpoint) as
  the primary source for Node.js/Composer — rejected as primary, kept only as validation for the
  fallback hint list: `ddev __complete`'s own output for these two fields is already curated hints
  rather than an exhaustive list (matching the docs' "or any version" language), so there's no
  accuracy gap left to close with a second network call.

## Addendum

Manual testing after implementation showed `ddev __complete config --nodejs-version=` is sparser
in practice than assumed above: against the installed v1.25.2 it returns only `24`, `auto`, and
`engine` — the current default plus two keywords, not a spread of common versions — which read as
broken in the combo-box's suggestion menu rather than merely non-exhaustive. Recent LTS majors
(`18`, `20`, `22`, `24`) are now merged in ahead of `ddev`'s own hints for this one field. This
doesn't reopen the core decision (`ddev __complete` stays the source for every closed-enum field,
and `nodejsVersion` still accepts any typed value regardless of what's suggested) — it only
concedes that "curated hints" wasn't an accurate description of what this particular flag returns.

## Consequences

- DDock now has an implicit runtime dependency on `ddev __complete config` continuing to exist and
  support these specific flags — an internal cobra mechanism, not documented public API, so a
  future DDEV release could change its output shape with no changelog entry. The static fallback
  list absorbs that risk; this is deliberately not routed through a new DDEV version strategy
  conformance (ADR-0012's seam exists for documented/decode-shaped drift, not an undocumented CLI
  introspection mechanism).
- Populating a constrained field's control now requires a live process call rather than a
  compile-time constant, consistent with this project's existing stance (ADR-0010, CONTEXT.md's
  "Declared configuration") that a live command call is trusted over anything mirrored or assumed.
