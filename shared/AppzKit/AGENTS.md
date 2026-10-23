# AppzKit

Shared Swift Package (macOS 14+, Swift 6 language mode, tools 6.4) for TapMouse, Monitor-Z, Translat-Z, and Seek.

## Modules & Roles
- `Sources/AppzHotKey` / `Tests/AppzHotKeyTests`: High-priority key event tap interceptor, shortcut recording, Carbon global hotkeys (`AppzShortcut.parseGlobalHotKey` / `isValidGlobalHotKey` for stored hotkey strings).
- `Sources/AppzPermissions` / `Tests/AppzPermissionsTests`: Reactive permission coordinator & SwiftUI permission flows; `MacPermissionType.isGranted` for live, thread-safe checks outside the UI.
- `Sources/AppzUI` / `Tests/AppzUITests`: macOS UI system (`AppzFloatingPanel` launcher panel, `AppzPopupPanel` interactive popup panel, `AppzAboutView`, `AppzSettingsCard`, `AppzSettingsRow`, `CustomSegmentedPicker`, `MacVisualEffectView`, `CapsuleSlider`).
- `Sources/AppzFoundation` / `Tests/AppzFoundationTests`: `LaunchAtLoginManager`, `AppLogger`, `SystemSettingsURLs`, `AppInstanceGuard` (single instance per app).

## Shared app config (outside the package)
- `../make/app.mk`: common Makefile targets; each app sets `APP` and includes it.
- `../Config/xcodegen-base.yml`: XcodeGen base (Swift version, deployment target, AppzKit package, `AppzApp` signing template with `Signing.xcconfig`).
- `../Config/swiftlint-base.yml` (Seek, Translat-Z) and `../../.swiftformat` (all apps) for lint/format.

## Commands
- Test: `swift test`
- Build: `swift build`
- Git remote: `git@github.com:huyappz/appz-kit.git`
