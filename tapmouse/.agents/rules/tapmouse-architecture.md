# TapMouse Architecture & Coding Guidelines

## 1. Pure Core Principle
- `MacMouseCore` must remain 100% pure Swift without importing `AppKit`, `SwiftUI`, or windowing dependencies.
- All core business logic (mappings, button actions, gestures, normalizers, config serialization) must be thoroughly verifiable in `Tests/MacMouseCoreTests` and `MacMouseCoreChecks`.

## 2. Event Tap & System Safety
- `EventTapController` uses `CGEventTapCreate` to intercept mouse events. Never block mouse events unconditionally or cause hangs.
- When an event tap fails or accessibility permission is missing (`AXIsProcessTrusted`), fail safely and pass raw events through.
- Trackpad gesture recognizer (`RawTouchTrackpadRecognizer`) operates on raw Multitouch events; always clamp coordinate and delta calculations.

## 3. Configuration & State Persistence
- Settings (`ButtonActionSettings`, `TrackpadGestureSettings`, `MouseScrollSettings`) must be Codable structs.
- Persist state exclusively through `ConfigStore`. Avoid ad-hoc UserDefaults mutations in view components.

## 4. Verification Workflow
- Incremental check: `make test-fast` (runs `MacMouseCoreChecks` in <0.1s).
- Full regression check: `make test` (builds and executes full XCTest suite).
