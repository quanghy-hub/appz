# TapMouse (MacMouse)

macOS menu bar utility for customizable mouse buttons, scroll behaviors, and trackpad gestures. Built with Swift / SwiftUI & AppKit.

## Entry Points
- FSM spec & invariants (BẮT BUỌC đọc trước khi sửa FSM): `Sources/MacMouseCore/STATE_MACHINE.md`
- App lifecycle: `Sources/MacMouseApp/TapMouseApp.swift`, `AppDelegate.swift`
- Event tap & input routing: `Sources/MacMouseApp/EventTapController.swift`
- Trackpad gesture recognizer: `Sources/MacMouseApp/RawTouchTrackpadRecognizer.swift`
- Core mapping & business logic: `Sources/MacMouseCore/MappingEngine.swift`, `ConfigStore.swift`
- Fast verification CLI: `Tests/MacMouseCoreChecks/main.swift`

## Directory Roles
- `Sources/MacMouseApp/`: macOS UI (SwiftUI settings, menu bar manager) & system event tap controllers.
- `Sources/MacMouseCore/`: Pure Swift engine (mappings, actions, config, normalizer) without UI dependencies.
- `Tests/MacMouseCoreChecks/`: Standalone CLI diagnostic runner for sub-second verification.
- `Tests/MacMouseCoreTests/`: XCTest suite for mapping engine, combo actions, and config serialization.

## Essential Commands
- `make build`: Build MacMouseApp, MacMouseCoreChecks, and test bundle
- `make test-fast`: Sub-second sanity verification via `MacMouseCoreChecks`
- `make test`: Run `MacMouseCoreChecks` + full XCTest suite
- `make check`: Format check, lint check, and run all tests
- `make run`: Launch Debug MacMouse.app build
