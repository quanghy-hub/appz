# AppzKit

Shared Swift Package (macOS 14+) for TapMouse, Monitor-Z, and Translat-Z.

## Modules & Roles
- `Sources/AppzHotKey` / `Tests/AppzHotKeyTests`: High-priority key event tap interceptor, shortcut recording, Carbon global hotkeys.
- `Sources/AppzPermissions` / `Tests/AppzPermissionsTests`: Reactive permission coordinator & SwiftUI permission flows.
- `Sources/AppzUI` / `Tests/AppzUITests`: macOS UI system (`AppzFloatingPanel`, `AppzAboutView`, `AppzSettingsCard`, `AppzSettingsRow`, `CustomSegmentedPicker`, `MacVisualEffectView`, `CapsuleSlider`).
- `Sources/AppzFoundation` / `Tests/AppzFoundationTests`: `LaunchAtLoginManager`, `AppLogger`, `SystemSettingsURLs`.

## Commands
- Test: `swift test`
- Build: `swift build`
- Git remote: `git@github.com:huyappz/appz-kit.git`
