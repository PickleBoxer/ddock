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

`CODE_SIGN_STYLE` is `Automatic` ("Sign to Run Locally") — no stable identity or paid Apple
Developer account needed. That's only a requirement for apps that request a TCC-gated permission
(Accessibility, Input Monitoring, etc.), since macOS ties those grants to the code signature and
forgets them when the signature changes between builds. DDock requests none — the menu bar item is
a plain `MenuBarExtra`, and `DDEVService`/`Toolchain` shell out via plain `Process` — so there's
nothing for a rebuild to lose. Revisit this if that ever changes.

## Editor (VS Code) code-intelligence

Autocomplete / go-to-definition come from SourceKit-LSP driven by a `buildServer.json`. Generate it
once (it's machine-specific and git-ignored):

```sh
brew install xcode-build-server
xcode-build-server config -project DDock.xcodeproj -scheme DDock \
    --build_root "$PWD/build/DerivedData"
```

`--build_root` matches the fixed path the VS Code build task / F5 use, so the editor indexes what
you actually build. Do a build once (⌘⇧B or F5) to populate it. In VS Code, **F5** builds and
launches the app; changes always apply (fixed build path — no need to delete `build/`).

## Tests

No XCTest target yet (see [`AGENTS.md`](../AGENTS.md)) — nothing to run.
