# A DDEV-version strategy seam is introduced ahead of a second version to support

DDock now resolves the installed `ddev` binary's version once per launch (cached for the session,
the same rationale as `UserEnvironment.shared` in ADR-0003) and routes command-argument
construction — plus interpretation of the Project Config page's file-sourced fields, the file-read
exception noted in ADR-0010 — through a version-gated strategy type, with exactly one conformance
today covering the currently-documented DDEV version. (At the time this ADR was written, the
Project Config page didn't yet exist and `share_default_provider` was the only known file-sourced
field; ticket 07 later filled the seam's two requirements in — parsing the full file-sourced field
set, and joining a list field's edited values into the string `ddev config` expects — as its first
real consumer.) This is a deliberate exception to this
project's usual stance against building flexibility ahead of need — made on explicit request, so
that a future DDEV release changing either surface becomes a new conformance rather than edits
scattered through existing decode/command code, rather than waiting until a second version's actual
differences are known to design the seam reactively. The seam deliberately does *not* extend to
general `-j` command-output decoding — that's DDEV's own documented, versioned public contract and
already tolerates additive change via plain optional-field decoding; the seam exists for the
undocumented surfaces (the one file-read exception, argument shape) where real drift risk
concentrates.

## Consequences

- Falling outside every known conformance's version range isn't a distinct failure mode — DDock
  falls back to the closest known strategy and proceeds optimistically, with no separate warning
  shown. If that version's shape has actually diverged, it surfaces as an ordinary decode or
  command failure at the point of use, not as a dedicated "unsupported version" state.
- DDock never needs to resolve DDEV's global directory at all (see ADR-0010) — the only surviving
  file read uses an `approot` already known from a command response, so there's no global-directory
  resolution logic for this seam (or anything else) to cover.
