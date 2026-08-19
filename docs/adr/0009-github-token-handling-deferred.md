# GitHub token/rate-limit handling is deferred, not solved

The add-on manager has no GitHub token or rate-limit handling. This is deliberate, not an
oversight: a menu-bar app launched via LaunchServices generally does not see
`export DDEV_GITHUB_TOKEN=...` set in a login shell's rc file, so naively reading
`ProcessInfo.environment` wouldn't find a token most users have configured.

## Related

ADR-0003 (`UserEnvironment.shared`) solves exactly this class of problem — a LaunchServices-launched
app not seeing the login shell's environment — for `PATH` specifically, by spawning the login
shell once and caching the result. The same approach could extend to a GitHub token if this
gets prioritized, but hasn't been done yet.
