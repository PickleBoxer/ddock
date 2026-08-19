# Data is fetched at launch and on activation, never polled

Project data is fetched once at app launch and re-fetched when the app regains focus from a
*different* app (via `.refreshOnAppActivation`, wrapping
`NSApplication.didBecomeActiveNotification`) — never on a recurring timer/poll, and never on
switching between two of DDock's own already-open windows.

## Why

This was the app's first use of `NotificationCenter`, chosen deliberately over a `Timer`-based
polling model. Sets the standing convention for any future refresh need: react to a real
external-focus event, don't poll.
