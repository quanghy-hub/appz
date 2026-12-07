# Appz Monorepo — Architecture

High-level map of the repository: what each shared module owns, how each app moves data, how the build
works, and how things are tested. Per-app detail lives next to the code (for example
`tapmouse/Sources/TapMouseCore/STATE_MACHINE.md` for the TapMouse mouse-button FSM).

## 1. Repository layout

```text
shared/
  AppzKit/            Swift Package (products: AppzFoundation, AppzUI, AppzHotKey, AppzPermissions,
                      AppzHub, AppzClipboard, AppzPasteboard)
    Sources/…         One directory per product, no UI/engine split beyond that
    Tests/…           One Swift Testing target per product
  Config/
    xcodegen-base.yml Shared XcodeGen spec: Swift 6.0, macOS 14.4 baseline, AppzKit package, AppzApp template
    Signing.xcconfig  Signing/team/hardened-runtime settings referenced by the AppzApp template
    swiftlint-base.yml Optional shared SwiftLint config
  make/app.mk         Common Makefile targets (format, lint, build, install, run, generate, clean)
  scripts/            Repo-level helper scripts (build/sign, monitor helpers)
monitor/  tapmouse/  translat-z/  seek/
  project.yml         XcodeGen spec: targets, Info.plist properties, entitlements, post-build scripts
  Makefile            Sets APP (and options), includes ../shared/make/app.mk, adds test/check targets
  Sources/  Tests/    App code and test bundles
docs/                 This document
```

Every app is an `LSUIElement` agent (`Info.plist`), i.e. menu bar or floating panel only. Each app owns
its XcodeGen spec and Makefile; nothing app-specific is pushed into `shared/`.

## 2. AppzKit modules

`shared/AppzKit/Package.swift` declares seven static library products, all macOS 14.4+ and Swift 6 mode.

| Product | Owns | Key types |
| --- | --- | --- |
| `AppzFoundation` | Process/app plumbing with no UI | `AppInstanceGuard` (single instance per app), `AppLogger` (OSLog categories), `LaunchAtLoginManager` (`SMAppService.mainApp`), `SystemSettingsURLs` (deep links to Privacy panes), `AppzFrontmostAppTracker`, `AppzFileLog` (rotating file log), `AppzKeychain` (Keychain facade with injectable backend) |
| `AppzHotKey` | Global shortcut registration, recording, and key interception | `AppzGlobalHotKeyManager` (Carbon `RegisterEventHotKey`), `AppzHighPriorityEventTap` (head-inserted `.cghidEventTap`), `AppzShortcutMonitor` (press/release/tap/chord/Esc), `AppzShortcut`/`AppzKeyModifier` (also Codable for stored configs), `AppzShortcutRecorder` + recorder field/window |
| `AppzPermissions` | Reactive permission state and permission UI | `MacPermissionType`, `PermissionItem`, `PermissionChecker`, `PermissionCoordinator` (activation/polling refresh), `AppzPermissionView`, `AppzPermissionWindowController` |
| `AppzUI` | Shared visual language, panels and shared AppKit chrome | `AppzFloatingPanel`, `AppzPopupPanel`, `PanelFrameClamping`, `PanelOutsideClickDismissalMonitor`, `AppzSettingsCard`/`AppzSettingsRow`, `CapsuleSlider`, `CustomSegmentedPicker`, `MacVisualEffectView`, `AppzStatusItem`, `AppzSettingsWindowController`, `AppzSettingsSplitLayout`/`AppzSettingsMetrics` |
| `AppzHub` | About/update UI shared by every app | `AppMetadata`, `SemanticVersion`, `GitHubReleaseClient`, `UpdateChecker`, `HubTokenStore`, `AppzAboutCard` |
| `AppzClipboard` | Clipboard history storage, manifest and thumbnails | `ClipboardManager`, disk store, `ClipboardContentWriting`, `ClipboardEnvironment` |
| `AppzPasteboard` | Safe pasteboard snapshot/restore and synthetic paste | `AppzPasteboard` (`snapshot`/`restore`/`writeText`/marker ownership/`postCommandV`), `AppzPasteboardMarker` |

Dependency direction inside the package: `AppzFoundation` at the bottom and `AppzUI` has no dependencies;
`AppzPermissions` uses `AppzFoundation` + `AppzUI`; `AppzHotKey` uses `AppzUI`; `AppzHub` uses `AppzUI` + `AppzFoundation`;
`AppzClipboard` and `AppzPasteboard` are dependency-free.

## 3. Apps: entry point and data flow

### Monitor-Z (`monitor/`)

- Entry point: `MonitorZApp.swift` (`@main`, SwiftUI `App` + `MenuBarExtra`). It guards single-instance
  via `AppInstanceGuard`, then builds a container of view models and starts polling.
- Data flow (polling loop): `SystemMonitorViewModel.pollingTask` wakes on the configured interval →
  `NetworkInterfaceManager` (SCDynamicStore, cached primary interface) → `NetTrafficStatReceiver`
  (`getifaddrs`) and `SystemStatsMonitor` (Mach/IOKit CPU, RAM, battery) → `@Published` state on the
  main actor → `MenuBarIconViewModel` redraws the menu bar icon and `MenuContentView` re-renders.
- Audio: `AudioSessionCatalog` lists audible processes; `ProcessVolumeEngine`/`ProcessGainRenderer`
  create a CoreAudio process tap (`AudioHardwareCreateProcessTap`, macOS 14.4+) with an aggregate
  device and apply gain with `vDSP_vsmul`. `BrowserAudioController` controls Safari/Chrome tab volume
  by running AppleScript off the main actor. `MusicBlockerService` observes `NSWorkspace` and can
  launch a validated replacement app.

### TapMouse (`tapmouse/`)

- Entry point: `TapMouseApp.swift` (`@main`, AppKit `NSApplication` in `.accessory` mode) with
  `AppDelegate` + `RuntimeManager` owning a `MappingEngine`.
- Data flow: `CGEvent.tapCreate` (`EventTapController`) → `MouseInputNormalizer` (raw event →
  normalized button/press model) → `MappingEngine` (gesture/combo resolution) → `ActionRunner` /
  `ActionRegistry` → concrete actions (keyboard shortcut, media, navigation, system control, window
  management). Trackpad gestures take a separate path: `RawTouchTrackpadRecognizer` →
  `TrackpadGestureController`.
- `Sources/TapMouseCore/` is the UI-free engine (settings, mapping, actions, normalizer) so it can be
  compiled into test and CLI targets. `STATE_MACHINE.md` in that directory is the behavioral contract
  (states, timings, invariants) for `EventTapController` and `ButtonClickActionRecognizer`.

### Translat-Z (`translat-z/`)

- Entry point: `Main.swift` (`@main` + `NSApplication`, single-instance guard) → `AppDelegate`, which
  wires `AppHotKeyCoordinator` (registers shortcuts through AppzKit) and `AppActionCoordinator`.
- Data flow: hotkey/menu action → `ScreenCaptureService` (region or window via `screencapture`) or
  `AccessibilitySelectionReader` (selected text) → `OCRManager` (`VNRecognizeTextRequest`) →
  `TranslationManager` + `TranslationEngineRegistry` (Google, Youdao, MyMemory, offline phrasebook;
  Youdao credentials in Keychain) → `PanelWindowManager` renders the result panel; `ClipboardManager`
  and `ClipboardHistoryStore` handle copy/paste and history (ClipZ).

### Seek (`seek/`)

- Entry point: `Main.swift` (`@main` + `NSApplication`, single-instance guard) → `AppDelegate`, which
  registers the global shortcut through `SeekHotKeyController` (backed by
  `AppzGlobalHotKeyManager`) and owns the panel, settings window and permission manager.
- Data flow: hotkey → `SearchPanelController.toggle()` → `SearchViewModel`. App mode: `AppScanner`
  indexes standard `/Applications` roots, `AppMatcher` ranks matches, `UsageStore`/`RecentStore` bias
  ordering, `RunningApps` marks live processes, Enter launches. Folder mode (query starts with `/`):
  `FolderIndexer` scans configured roots with `fd` (`FdIndexer`, embedded in the bundle) and falls back
  to a native FileManager scan. `SmartPasteController` rewrites ⌘V to ⌃V in terminals when the
  clipboard holds only an image (needs Accessibility).

## 4. Build system

- XcodeGen is the source of truth: each app's `project.yml` includes `shared/Config/xcodegen-base.yml`
  and applies the `AppzApp` target template (signing config, deployment target, AppzKit package).
  `.xcodeproj` files are generated artifacts.
- `shared/make/app.mk` is included by every app Makefile after setting `APP`; it derives
  `$(APP).xcodeproj` and `xcodebuild -project … -scheme $(APP)`, regenerates the project when
  `project.yml` (or the shared spec / source list, per app) changes, and provides:
  `format`, `format-check`, `lint` (SwiftLint `--strict`), `build` (build only), `install` (build then
  copy into `INSTALL_DIR`, default `/Applications`), `run` (install + `open`), `generate`, `clean`,
  `setup`/`pre-commit`.
- The root `Makefile` fans out over `APPS := monitor tapmouse translat-z seek` for
  `generate-all`, `build-all`, `test-all`, `lint-all`, `format-all`, `clean-all`; AppzKit itself is
  built/tested through SwiftPM (`swift test --package-path shared/AppzKit`).
- `.github/workflows/ci.yml` runs `make lint-all` and `make test-all` on `macos-14` with
  `CODE_SIGNING_ALLOWED=NO`. There is no other CI configuration in the repository.

## 5. Generated artifacts and gitignore

Ignored, never committed: `*.xcodeproj`/`*.xcworkspace` (+ `xcuserdata/`, `*.xcuserstate`), `build/`,
`build_xcode/`, `dist/`, `DerivedData/`, `.derivedData/`, `.build/`, `.swiftpm`, `*.xcresult`,
`*.dSYM*`, `.DS_Store`, tool caches (`.claude/`, `.codebase-memory/`, `.ruff_cache/`), and
`.worktrees/`. Source of truth for these is `project.yml`, `Info.plist` files and Swift sources.

## 6. Testing strategy

- **AppzKit**: Swift Testing suites per module (`swift test --package-path shared/AppzKit`).
- **Monitor-Z, Translat-Z, Seek**: unhosted XCTest/Swift Testing bundles (`Monitor-ZTests`,
  `TranslatZTests`, `SeekTests`) — app sources are compiled into the test bundle, so tests never launch
  the real app or touch its data.
- **TapMouse**: `TapMouseCoreTests` (engine/FSM, including `StateMachineInvariantsTests` that lock the
  documented timings) and `TapMouseAppTests` (app-side controllers). `TapMouseCoreChecks` is a
  standalone CLI diagnostic runner used by `make test-fast` for sub-second feedback; the full suite is
  what `make test` and `test-all` run.
- Root `make test-all` runs everything in order: AppzKit via SwiftPM, then each app's test target.

## 7. CI and developer tooling

> This section supersedes §4's note that `.github/workflows/ci.yml` is a single `lint-and-test` job.
> The policy decisions behind it are recorded as ADRs: [`docs/adr/README.md`](adr/README.md),
> [ADR-0001 CI split and hardware tests](adr/ADR-0001-ci-split-and-hardware-tests.md),
> [ADR-0002 Toolchain pinning](adr/ADR-0002-toolchain-pinning.md). Onboarding and gates:
> [`CONTRIBUTING.md`](../CONTRIBUTING.md).

CI is split by cost and by hardware requirement, so a cheap failure is never queued behind an
expensive one and a hardware-flaky suite cannot gate a merge:

| Workflow | Job | Runs on | Blocking | Command |
| --- | --- | --- | --- | --- |
| `ci.yml` | `static` | `macos-14` | yes | `make lint-all` (`swiftformat --lint` + `swiftlint --strict`, no build) |
| `ci.yml` | `unit` (matrix: `AppzKit`, `monitor`, `translat-z`, `seek`, `tapmouse-core`) | `macos-14` | yes, per module | `swift test --package-path shared/AppzKit`, `make -C <app> test`, `make -C tapmouse test-fast` |
| `ci.yml` | `integration` | `macos-14` (to move to `self-hosted, macos, appz-hw`) | **no** — `continue-on-error` until that runner exists | `make -C tapmouse test` (boots the real app; needs Accessibility/Input Monitoring TCC grants that hosted VMs cannot persist) |
| `sanitizers.yml` | `appzkin-tsan` | `macos-14` | **no** — advisory until race-clean twice | `swift test --sanitize=thread --package-path shared/AppzKit` (weekly, on AppzKit PRs, on demand) |
| `coverage.yml` | `module` (matrix over all five modules) | `macos-14` | no threshold | `scripts/coverage-all.sh <module>` on `main`, nightly, on demand; uploads `.build/coverage/` |

Every workflow declares a per-job `timeout-minutes` and a per-ref `concurrency` group with
`cancel-in-progress: true`. Caches: Homebrew bottles keyed on the tool pins, SwiftPM
dependency checkouts keyed on `Package.swift`/`Package.resolved`, and one DerivedData cache per module
keyed on `**/project.yml` + `shared/Config/**`.

Tooling lives in the repository, not in a CI-only script:

- `scripts/ci/install-tooling.sh` installs the pinned XcodeGen/SwiftLint/SwiftFormat/fd, preferring a
  versioned Homebrew formula when one exists and annotating drift otherwise.
- `scripts/doctor.sh` backs `make doctor` (versions vs pins, `xcode-select`, hook state; `STRICT=1` to fail).
- `scripts/coverage-all.sh` backs `make coverage-all` (per-module `.xcresult` + `xccov` text reports in
  `.build/coverage/`, never fails on a threshold).
- `scripts/pre-commit` is installed by `make hooks` into `.git/hooks/pre-commit` — SwiftFormat `--lint`
  per config root and SwiftLint `--strict` per changed module, on staged Swift files only.
- Root `make test-all` collects a per-module pass/fail summary and exits non-zero at the end instead of
  aborting on the first failure; `make tsan` reproduces the sanitizer job locally.
- `.swift-version` pins the Swift language mode (`6.0`); tool versions are pinned in the workflow `env:`
  blocks and the root `Makefile` (see ADR-0002).
