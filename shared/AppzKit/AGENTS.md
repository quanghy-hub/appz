# AppzKit

Shared Swift Package (macOS 14.4+, Swift 6 language mode, tools 6.4) for TapMouse, Monitor-Z, Translat-Z, Seek, and Dictation-Z.

## Modules & Roles
- `Sources/AppzHotKey` / `Tests/AppzHotKeyTests`: High-priority key event tap interceptor, `AppzShortcut` (Codable, display/storage strings, Carbon modifiers), `AppzShortcutMonitor` (press/release/tap/chord/Esc for push-to-talk hotkeys), shortcut recording, Carbon global hotkeys (`AppzShortcut.parseGlobalHotKey` / `isValidGlobalHotKey` for stored hotkey strings).
- `Sources/AppzPermissions` / `Tests/AppzPermissionsTests`: Reactive permission coordinator & SwiftUI permission flows; `MacPermissionType.isGranted` for live, thread-safe checks outside the UI.
- `Sources/AppzUI` / `Tests/AppzUITests`: macOS UI system (`AppzFloatingPanel` launcher panel, `AppzPopupPanel` interactive popup panel, `AppzSettingsCard`, `AppzSettingsRow`, `AppzStatusItem`, `AppzSettingsWindowController`, `CustomSegmentedPicker`, `MacVisualEffectView`, `CapsuleSlider`).
- `Sources/AppzFoundation` / `Tests/AppzFoundationTests`: `LaunchAtLoginManager`, `AppLogger`, `SystemSettingsURLs`, `AppInstanceGuard` (single instance per app), `AppzFileLog` (rotating log file), `AppzKeychain` (shared Keychain facade with migration).
- `Sources/AppzHub` / `Tests/AppzHubTests`: `AppMetadata`, `SemanticVersion`, GitHub Releases `UpdateChecker`, `AppzAboutCard` (about/update UI), Keychain GitHub token store.
- `Sources/AppzClipboard` (tests stay in Translat-Z): clipboard history storage, manifest, item factory, thumbnails.
- `Sources/AppzPasteboard` / `Tests/AppzPasteboardTests`: pasteboard snapshot/restore, marker ownership, modifier release, ⌘V posting, secure-input check.

## Shared app config (outside the package)
- `../make/app.mk`: common Makefile targets; each app sets `APP` and includes it.
- `../Config/xcodegen-base.yml`: XcodeGen base (Swift version, deployment target, AppzKit package, `AppzApp` signing template with `Signing.xcconfig`).
- `../Config/swiftlint-base.yml` (Seek, Translat-Z) and `../../.swiftformat` (all apps) for lint/format.

## Commands
- Test: `swift test`
- Build: `swift build`
- Git remote: `git@github.com:huyappz/appz-kit.git`
