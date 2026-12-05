# TapMouse

TapMouse is a macOS menu bar utility for customizable mouse buttons, scroll behaviors, and trackpad gestures. Built with Swift / SwiftUI & AppKit, it runs as an `LSUIElement` agent in the background.

## Key Features

- **Customizable mouse buttons**: Remap left / right / middle / extra buttons to actions, shortcuts, or app launches.
- **Hold combos**: Press-and-hold a button to arm a combo layer, then press a second button to trigger mapped actions.
- **Smart scroll**: Adjustable scroll speed, direction, and per-app scroll behavior.
- **Trackpad gestures**: Multi-finger taps, swipes, edge swipes, and long-press recognition via the raw-touch recognizer.
- **Bounce filter & watchdog**: Debounces chattering switches and recovers stuck drag sessions automatically.
- **Menu bar manager**: Native macOS settings window, permission sheets, and quick toggles.

## Architecture

- `Sources/TapMouse/`: macOS UI (SwiftUI settings, menu bar manager) & system event-tap controllers.
- `Sources/TapMouseCore/`: Pure Swift engine (mappings, actions, config, normalizer) without UI dependencies.
- `Sources/TapMouseCore/STATE_MACHINE.md`: FSM spec & invariants — read before touching the FSM.
- `Tests/TapMouseCoreChecks/`: Standalone CLI diagnostic runner for sub-second verification.
- `Tests/TapMouseCoreTests/`: XCTest suite for mapping engine, combo actions, and config serialization.

## Requirements

- **macOS:** 14.4 or later
- **Xcode:** 16.0 or later
- **Permissions:** Accessibility (event tap) and Input Monitoring (trackpad gestures)

## Installation & Build

1. `make generate` (regenerates `TapMouse.xcodeproj` via XcodeGen from `project.yml`).
2. `make install` (builds `TapMouse.app` and installs a signed copy to `/Applications`; `make build` only compiles).
3. `make run` (launches `/Applications/TapMouse.app`).
4. `make test` (runs `TapMouseCoreChecks` + full XCTest suite) or `make test-fast` for sub-second sanity checks.
