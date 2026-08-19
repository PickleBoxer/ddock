# Constructor injection is the default; UserEnvironment.shared is a deliberate, narrow exception

`Container` is DDock's composition root and is built with explicit constructor injection — no
`.shared`, by design. `UserEnvironment.shared` breaks that rule on purpose: resolving the
user's login-shell `PATH` means spawning a real shell, which is too slow to repeat per command,
so the resolved value is cached once per launch in a `static let shared` actor and reused across
every concurrent `Shell` call. The exception is scoped to one expensive-to-compute,
safe-to-cache, side-effect-free value — not a general retreat from constructor injection.

## Considered options

- Threading the resolved `PATH` down from `Container` through every call site — rejected, would
  force every tool-service method to accept `PATH` as a parameter for a value that never
  changes within a launch.
- A plain constant computed in `Container.init()` — rejected, loses the actor's concurrency-safe
  caching and would resolve the PATH even when nothing needs it yet.

## Related

ADR-0009 (GitHub token handling deferred) rests on the same underlying constraint this type
exists to work around: a LaunchServices-launched app doesn't inherit the login shell's
rc-file environment.
