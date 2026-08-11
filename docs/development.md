# Development

How to build and run DDock.

## Requirements

- macOS 26.5 or later, Xcode 26 — provides the Swift 6 toolchain and SDK this project targets
  (see [`AGENTS.md`](../AGENTS.md)).

## Build & run

Open the project in Xcode and run it:

```sh
open DDock.xcodeproj    # then press ⌘R
```

Or from the command line:

```sh
xcodebuild -project DDock.xcodeproj -scheme DDock -configuration Debug build
```

`xcodebuild` uses whatever `xcode-select` points at; if that's the Command Line Tools rather than
Xcode, prefix with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` (Swift 6 language
mode and the macOS 26.5 SDK aren't in the CLT).

`DDock.xcodeproj` is committed and hand-maintained — no XcodeGen/`project.yml`. The project uses a
filesystem-synchronized group (`PBXFileSystemSynchronizedRootGroup`), so adding, moving, or
renaming a source file needs no `project.pbxproj` edit; Xcode picks it up from disk automatically.

## Signing

`CODE_SIGN_STYLE` is `Automatic`, with `DEVELOPMENT_TEAM` set to a real Apple Development team —
not ad-hoc "Sign to Run Locally". This is already the most stable identity available for this
project: a single `Apple Development` certificate, consistently rooted in Apple's CA with a fixed
team identifier — confirmed via `codesign -dvvv` on a normal build.

DDock does now request a TCC-gated permission (the caveat this section used to end with): **App
Management** (`kTCCServiceSystemPolicyAppData`, "'DDock.app' would like to access data from other
apps"), surfaced by both `DDock.app` and `DDockFinderSync`. Expect a fresh prompt on *every* Debug
rebuild regardless of signing identity — confirmed via `log stream --predicate 'subsystem ==
"com.apple.TCC"'` while reproducing it: this permission's grant is tied to a per-binary verifier
macOS recomputes on each launch (`UpdateVerifierData` in the TCC log), and Xcode produces a
genuinely different compiled binary on every build. A stable, non-Apple self-signed identity (the
approach in [tinycast's signing.md](https://github.com/abue-ammar/tinycast/blob/main/docs/signing.md),
evaluated and rejected for DDock) doesn't help — it's not an identity-stability problem, and it's a
dead end regardless: `DDockFinderSync`'s App Sandbox + App Group entitlements require a real Apple
provisioning profile, which Xcode's build system enforces independently of what the signing
identity itself can do, and Finder Sync extensions are required by Apple to be sandboxed. This
re-prompting is an expected cost of iterating on Debug builds, not a signing defect — it goes away
for Release/distributed builds, where the binary doesn't change between launches.

Keep DerivedData at one consistent path — mixing `-project DDock.xcodeproj` and `-project
ddock.xcodeproj` (or similar case differences) produces separate DerivedData folders, and a
changing install location is a second, avoidable source of re-prompting on top of the per-binary
one above.

## Editor (VS Code) code-intelligence

Autocomplete / go-to-definition come from SourceKit-LSP driven by a `buildServer.json`. Generate it
once (it's machine-specific and git-ignored):

```sh
brew install xcode-build-server
xcode-build-server config -project DDock.xcodeproj -scheme DDock
```

Leave `--build_root` unset — `xcode-build-server` then reads it from `xcodebuild -showBuildSettings`,
which resolves to the same DerivedData folder Xcode.app itself builds into. That matters because
Xcode and VS Code used to each build into their own separate DerivedData, so whichever one you
hadn't used recently fell behind — SourceKit-LSP would report false "Cannot find type in scope"
errors for symbols added since its last build. `.vscode/build-debug.sh` (what the VS Code build
task and F5 run) builds without `-derivedDataPath` for the same reason, so it always lands in
Xcode's own folder too — one index, kept warm by either tool. It also refreshes `.compile` (the
flags database) from the build log, and repoints the `build/DDock.app` symlink at wherever
DerivedData actually put the app, since that folder's name includes a machine-specific hash that
`launch.json`/`tasks.json` can't hard-code. Do a build once (⌘⇧B or F5) to populate everything.

## Tests

No XCTest target yet (see [`AGENTS.md`](../AGENTS.md)) — nothing to run.
