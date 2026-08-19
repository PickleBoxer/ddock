# Core tool onboarding is detect-and-inform only; optional feature dependencies may be auto-installed

Homebrew/Docker/DDEV onboarding never runs remediation commands on the user's behalf — it
detects and links out only. ngrok and cloudflared are the one deliberate exception: because
they're optional and scoped entirely to the "Share via Tunnel" feature, DDock does run
`brew install <formula>` for them directly.

## Why

Recorded as one decision with an explicit carve-out so the asymmetry reads as intentional
rather than something a future change should "fix" into either "auto-install everything" or
"never auto-install anything."
