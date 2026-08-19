# Finder integration runs as a sandboxed Finder Sync Extension, not NSServices

Finder integration originally shipped as `NSServices`, specifically to avoid sandboxing — the
main DDock app keeps App Sandbox off project-wide (see `AGENTS.md`). That was reversed once a
top-level Finder context-menu item was confirmed as a hard requirement: `NSServices` is
permanently confined to a "Services" submenu with no way out. `DDockFinderSync` is the only
sandboxed target in the repo; the main app is unaffected.

## Consequences

Forces real IPC between the two processes, since the extension is now a genuinely separate
process. This ended up as three mechanisms, each solving a different, non-overlapping problem
rather than one being a redundant substitute for another:

- **`ddock://finder-action` URL scheme** (not XPC) — one-shot action dispatch (config/info/
  delete) from the extension to the main app, matching Apple's documented custom-URL-scheme
  pattern for one app handing a request to another.
- **App Group (`group.com.DDock`) + `UserDefaults(suiteName:)`** — carries the "watched project
  roots" list (see `CONTEXT.md`) one-way, main app → extension. Necessary because
  `FIFinderSyncController` needs this config synchronously whenever the extension process
  starts, including when the main app isn't running — a URL scheme has no query/pull semantics
  and can't serve "give me your current settings." Matches Apple's documented use of app groups
  for sharing preferences between an app and its extension.
- **Darwin notifications** (`CFNotificationCenterGetDarwinNotifyCenter`) — a live-update signal,
  independent of the App Group itself, telling an already-running extension to re-read the
  shared defaults when the watched-folder list changes.
