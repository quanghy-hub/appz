# TapMouse

macOS menu bar utility for customizable mouse buttons, scroll behaviors, and trackpad gestures. Built with Swift / SwiftUI & AppKit.

## Entry Points
- FSM spec & invariants (BẮT BUỌC đọc trước khi sửa FSM): `Sources/TapMouseCore/STATE_MACHINE.md`
- App lifecycle: `Sources/TapMouse/TapMouseApp.swift`, `AppDelegate.swift`
- Event tap & input routing: `Sources/TapMouse/EventTapController.swift`
- Trackpad gesture recognizer: `Sources/TapMouse/RawTouchTrackpadRecognizer.swift`
- Core mapping & business logic: `Sources/TapMouseCore/MappingEngine.swift`, `ConfigStore.swift`
- Fast verification CLI: `Tests/TapMouseCoreChecks/main.swift`

## Directory Roles
- `Sources/TapMouse/`: macOS UI (SwiftUI settings, menu bar manager) & system event tap controllers.
- `Sources/TapMouseCore/`: Pure Swift engine (mappings, actions, config, normalizer) without UI dependencies.
- `Tests/TapMouseCoreChecks/`: Standalone CLI diagnostic runner for sub-second verification.
- `Tests/TapMouseCoreTests/`: XCTest suite for mapping engine, combo actions, and config serialization.
- `Tests/TapMouseAppTests/`: XCTest for the app layer. The bundle compiles `Sources/TapMouse` directly (minus `TapMouseApp.swift`), so no host app and never a real event tap; drive controllers through injected seams (`Scheduler`/`ManualScheduler`, event posters, trust provider).

## Essential Commands
- `make build`: Build TapMouse, TapMouseCoreChecks, and test bundle
- `make test-fast`: Sub-second sanity verification via `TapMouseCoreChecks`
- `make test`: Run `TapMouseCoreChecks` + both XCTest bundles (exits non-zero on any failure)
- `make coverage`: Run both bundles with code coverage and print per-target/per-file numbers
- `make check`: Format check, lint check, and run all tests
- `make run`: Launch TapMouse.app

## Conventions
- Event tap callbacks, timers and controller state are main-thread only (the tap is on the main run loop). Never block in the callback: no `sleep`, no `Process`, no AX/IPC calls; use `Scheduler` for delays.
- New files under `Sources`/`Tests` regenerate the Xcode project automatically on `make`; the `.xcodeproj` is generated and untracked.
