# Settings and Project Config batch edits behind one Save, replacing per-field commit-on-blur

Both the global Settings surface and the Project Config page currently commit every field the
moment it's edited — text fields on blur/Enter, toggles/pickers immediately via a custom
`Binding` — writing straight to `ddev config global`/`ddev config` per field, with a per-field
revert-from-source on failure. This is now replaced by a **Draft**: local edits accumulate in
`*State` without touching disk, a bottom-bar Save button (disabled until the draft diverges from
the last-loaded snapshot) sends exactly the changed fields as flags on **one** batched `ddev
config`/`ddev config global` invocation, and every field — changed or not — is reloaded fresh from
source after any Save attempt, success or failure. Closing the surface (window close for
Settings, back-navigation for Project Config) with a dirty draft prompts Save/Discard/Cancel.

The two documented reasons per-field-commit existed — immediate feedback and isolated failure
recovery — are deliberately given up: a failed multi-flag invocation reverts the whole draft to
source rather than isolating which flag failed, because DDEV's stderr for `ddev config` is
human-oriented prose, not a structured per-flag error contract, so parsing it to attribute a
failure to one field would be brittle. This trades per-field isolation for atomicity, explicit
user intent (nothing is written until the user asks for it), and collapsing the global-write path
now-redundant list-wave refresh (`GlobalConfigState.apply` today calls
`projectListing.fetchProjects()` once per field commit) to once per Save.

A DDEV-project-container **restart** is a separate, DDEV-side concern from this Save: a config
write only takes effect on next `ddev start`/`ddev restart`, not live. DDEV's own docs confirm
this for `webserver_type`/`php_version`/`corepack_enable` and state it generally ("most settings
take effect at `ddev start`"), but leave every other field in scope — including every global flag
— undocumented either way. Rather than pretend to per-field precision the docs don't support, any
successful Save shows a dismissible "restart recommended" banner unconditionally, gated only on
whether the relevant project(s) are currently running (a stopped project already picks up the new
config on its next start, so restarting it is a no-op prompt). Global Settings' banner never names
specific running projects, for the same reason — that would imply a per-field certainty this
decision explicitly declines to claim.

## Considered options

- Curate a best-guess per-field "needs restart" allow-list from a mix of confirmed docs and
  reasonable inference — rejected: false precision that could quietly mislead a user into
  trusting an untested field as "documented safe," worse than an honest always-show banner.
- Parse `ddev config`'s stderr to attribute a batched failure to the specific flag that caused it,
  keeping other fields' drafts intact for a retry — rejected: that stderr is prose for human
  operators, not a versioned contract; DDock already treats "declared configuration" as
  command-sourced truth precisely because it doesn't trust anything it isn't reading back fresh
  (see ADR-0010), and parsing free text for field attribution violates that same principle.
- Offer a bulk "restart all running projects" action after a global Settings Save — rejected as
  out of scope: it's a system-wide action that would need its own design pass against the existing
  Project-lock/system-wide-lock mutual exclusion (ADR-0011), not a natural extension of batching a
  Save button.

## Consequences

- `ProjectConfigState`/`GlobalConfigState`'s doc comments describing per-field commit-on-blur and
  per-field revert-on-failure as deliberate (the reasoning ADR-0010 and CONTEXT.md's "Live state"
  section build on) no longer hold and must be rewritten alongside the implementation, not left as
  stale rationale for a pattern that no longer exists.
- The existing Restart action's immediate-fire, no-confirmation behavior (`ProjectStore.swift`) is
  reused as-is for the new banner's Restart button — no new confirmation step, since the app
  already treats project restart as a low-stakes, instantly-reversible action elsewhere.
