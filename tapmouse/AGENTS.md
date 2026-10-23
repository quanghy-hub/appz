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

## Essential Commands
- `make build`: Build TapMouse, TapMouseCoreChecks, and test bundle
- `make test-fast`: Sub-second sanity verification via `TapMouseCoreChecks`
- `make test`: Run `TapMouseCoreChecks` + full XCTest suite
- `make check`: Format check, lint check, and run all tests
- `make run`: Launch TapMouse.app
