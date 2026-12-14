# TextZ Architecture & Coding Guidelines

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
- Build only via Xcode (`TextZ.xcodeproj`, generated from `project.yml` via XcodeGen); there is no `Package.swift`.

## 4. Verification Workflow
- Test suite: `make test` (runs the XCTest suite via `xcodebuild test -scheme TextZTests`).
- Project build: `make build` (compiles via `xcodebuild` using the Makefile in `text-z/`).
- App execution: `make run` (builds and launches the app bundle).
