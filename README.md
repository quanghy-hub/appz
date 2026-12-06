# Appz

A monorepo for small macOS utilities that share one foundation (`shared/AppzKit`) and one design
system (`AppzUI`), and that are all generated with XcodeGen from per-app `project.yml` specs.

Every app is an `LSUIElement` menu bar / floating panel utility: no Dock icon, no main window, hotkey
or menu-bar driven.

## Modules

| Module | Path | Purpose |
| --- | --- | --- |
| AppzKit | `shared/AppzKit` | Shared Swift Package: `AppzFoundation`, `AppzHotKey`, `AppzPermissions`, `AppzUI`. |
| Monitor-Z | `monitor` | Menu bar network/system stats monitor with per-process audio mixer and Apple Music blocker. |
| TapMouse | `tapmouse` | Mouse button, scroll and trackpad gesture remapper driven by a CGEvent tap. |
| Translat-Z | `translat-z` | Floating panel for OCR screen translation, selection translation and clipboard history. |
| Seek | `seek` | Global-hotkey Spotlight-style launcher for apps and folders. |

## Requirements

- **macOS 14.4 or later** (all four apps target 14.4; Monitor-Z needs it for the CoreAudio process taps)
- **Xcode 16 or later** (Swift 6 language mode)
- **XcodeGen** `brew install xcodegen` — `.xcodeproj` files are generated, not meant to be edited
- **SwiftLint** `brew install swiftlint` and **SwiftFormat** `brew install swiftformat` — used by `make lint-all`
- **fd** `brew install fd` — Seek only; the build embeds it into `Seek.app`

## Commands

Run from the repository root:

```bash
make help          # list the commands below
make generate-all  # generate every .xcodeproj from project.yml
make build-all     # generate + build all apps (Release, no install)
make test-all      # AppzKit (swift test) + every app's XCTest suites
make lint-all      # swiftformat --lint + swiftlint --strict for AppzKit and every app
make clean-all     # remove generated projects and build caches
```

Per app the same targets exist, for example `make -C seek build`, `make -C seek test`,
`make -C seek install` (copies `Seek.app` into `INSTALL_DIR`, default `/Applications`),
`make -C seek run`, and `make -C <app> check` for format + lint + test + Release compile.

Note: `make test-all` is slow (~10 minutes) mainly because TapMouse's full XCTest suite boots the app.

## Layout

```text
shared/
  AppzKit/      Swift Package: Sources/{AppzFoundation,AppzHotKey,AppzPermissions,AppzUI} + Tests
  Config/       xcodegen-base.yml (shared spec + AppzApp template) and Signing.xcconfig
  make/app.mk   Common Makefile targets included by every app Makefile
  scripts/      Repo-level helper scripts
monitor/  tapmouse/  translat-z/  seek/
  project.yml   XcodeGen spec (targets, Info.plist properties, post-build scripts)
  Makefile      Sets APP and includes ../shared/make/app.mk, adds test/check targets
  Sources/      App code (TapMouse/Translat-Z also keep a UI-free core module here)
  Tests/        XCTest / Swift Testing suites
```

Generated on demand and git-ignored: `*.xcodeproj`, `build/`, `DerivedData/`, `.derivedData/`,
`*.xcresult`, `.build/`.

## Further reading

- `docs/ARCHITECTURE.md` — repo-wide architecture: shared modules, per-app data flow, build system, testing.
- `tapmouse/Sources/TapMouseCore/STATE_MACHINE.md` — the behavioral contract of the TapMouse mouse-button FSM; read it before changing the event tap or timing constants.
