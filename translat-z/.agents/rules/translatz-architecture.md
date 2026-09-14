# TranslatZ Architecture & Coding Guidelines

## 1. Concurrency & MainActor Discipline
- `AppDelegate`, `PanelWindowManager`, `PermissionManager`, and all UI SwiftUI views/panels are bound to `@MainActor`.
- Asynchronous tasks (network translation, OCR recognition, disk I/O) must execute on background tasks and route UI updates back to `@MainActor`.
- Clipboard monitoring and global hotkey handling must not stall user interactions.

## 2. Permissions & System Access
- System permissions are managed centrally through `PermissionManager.shared`.
- Required permissions:
  - **Screen Recording**: `CGPreflightScreenCaptureAccess()` -> deep link `x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture` (for OCR & window/region capture).
  - **Accessibility**: `AXIsProcessTrusted()` -> deep link `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility` (for reading highlighted text across apps).
- Live polling (0.8s) in `PermissionManager` automatically detects grants without app restarts.
- Missing permissions must trigger non-intrusive banners with one-click access to `PermissionWindowController`.

## 3. Build & Codesign Hygiene
- Always strip macOS extended attributes (`xattr -cr .`) before build/test to prevent codesign failures from file metadata detritus.
- Maintain compatibility with both Swift Package Manager (`Package.swift`) and Xcode (`TranslatZ.xcodeproj`).

## 4. Verification Workflow
- Test suite: `make test` (runs full XCTest + Swift Testing suite via `swift test`).
- Project build: `make build` (compiles targets via `swift build`).
- App execution: `make run` (builds and launches the app bundle).
