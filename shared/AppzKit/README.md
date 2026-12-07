# AppzKit

Shared Swift package (macOS 14.4+, Swift 6 language mode, tools 6.4) for the Appz apps:
**Monitor-Z**, **TapMouse**, **Translat-Z**, **Seek** and **Dictation-Z**.

## Module map

| Module | Test target | What it gives you |
| --- | --- | --- |
| `AppzHotKey` | `AppzHotKeyTests` | Highest-priority key event tap, shortcut type/recording (`AppzShortcut`, `AppzShortcutMonitor`, recorder UI), Carbon global hotkeys |
| `AppzPermissions` | `AppzPermissionsTests` | Reactive `PermissionCoordinator`, `AppzPermissionView`, warning banner, permission window controller |
| `AppzUI` | `AppzUITests` | Panels (`AppzFloatingPanel`, `AppzPopupPanel`), settings components (`AppzSettingsCard`/`Row`), `AppzStatusItem`, `AppzSettingsWindowController`, `CustomSegmentedPicker`, `MacVisualEffectView`, `CapsuleSlider`, `AppzSettingsSplitLayout`/`AppzSettingsMetrics` |
| `AppzFoundation` | `AppzFoundationTests` | `LaunchAtLoginManager`, `AppLogger`, `SystemSettingsURLs`, `AppInstanceGuard`, `AppzFileLog`, `AppzKeychain` |
| `AppzHub` | `AppzHubTests` | About/update card, `UpdateChecker` for GitHub Releases, `AppMetadata`, `SemanticVersion`, Keychain GitHub token |
| `AppzClipboard` | Tests stay in Translat-Z | Clipboard history storage, manifest, item factory, thumbnails |
| `AppzPasteboard` | `AppzPasteboardTests` | Safe pasteboard snapshot/restore, marker ownership, modifier release, ⌘V posting |

## Usage

Add the package (local path) and depend on the products you need:

```swift
dependencies: [.package(path: "../shared/AppzKit")],
targets: [.target(name: "MyApp", dependencies: [
    .product(name: "AppzHotKey", package: "AppzKit"),
    .product(name: "AppzUI", package: "AppzKit")
])]
```

### Hotkeys

```swift
// Global hotkey (Carbon, no polling, no battery cost). MainActor-only API.
let id = AppzGlobalHotKeyManager.shared.register(shortcut: AppzShortcut(modifiers: [.option], keyCode: 49, keyLabel: "Space")) {
    showPanel()
}
AppzGlobalHotKeyManager.shared.unregister(id: id)   // or unregisterAll()
```

```swift
// Stored string -> shortcut. Unknown tokens return nil instead of silently dropping a modifier/key.
if let shortcut = AppzShortcut.parseGlobalHotKey(stored) { … }

// Recording UI
AppzShortcutRecorderField(shortcut: $shortcut)                  // inline SwiftUI field
AppzShortcutRecorderWindowController.show { newShortcut in … }  // modal HUD (nil == cleared)
```

```swift
// Swallow every key while recording (HID tap -> session tap -> local monitor fallback).
let tap = AppzHighPriorityEventTap { type, keyCode, modifiers, characters in
    // return true to consume the event system-wide
    return keyCode == 53
}
tap.start()
tap.mode      // .stopped | .hidTap | .sessionTap | .localMonitorOnly
tap.stop()    // idempotent; also called from deinit
```

`AppzHighPriorityEventTap` is a real `Sendable` type: `start()`/`stop()`/`mode` may be called from any
thread (state lives in an `OSAllocatedUnfairLock`). No `@unchecked Sendable` is left in the module;
`swift test` includes property tests (all keyCodes 0...127, 1 000 seeded random cases) and soak tests
(200 start/stop cycles over fake tap/monitor seams).

## AppzHotKey public surface

| Symbol | Used by apps |
| --- | --- |
| `AppzHighPriorityEventTap` (`init(onEvent:)`, `start`, `stop`, `mode`, `Mode.hidTap/.sessionTap`) | Seek (SmartPasteController) |
| `AppzGlobalHotKeyManager` (`shared`, `register`, `unregister(id:)`, `unregisterAll()`) | Seek, Translat-Z |
| `AppzShortcut` (`modifiers`, `keyCode`, `keyLabel`, `displayString`, `storageString`, `isValidGlobalHotKey`, `parseGlobalHotKey`) | Seek, Translat-Z, TapMouse |
| `AppzShortcutRecorderField`, `AppzShortcutRecorderWindowController.show` | Seek, Translat-Z, TapMouse |
| `AppzShortcutRecorder` (all published state + `startRecording`/`stopRecording`) | none (reached only through the two UI wrappers) |
| `AppzShortcutRecorderWindowController.shared` / `init()` / `windowWillClose` | none |
| `AppzShortcut.parse(_:)`, `AppzShortcut.init?(event:)`, `AppzShortcut.description`, `AppzShortcut.carbonModifiers` | none |
| `AppzKeyNameResolver`, `AppzKeyModifier.displayName/.carbonFlag/.nsEventFlag/init?(token:)`, `NSEvent.ModifierFlags.appzKeyModifiers` | none |
| `AppzHighPriorityEventTap.Mode.stopped/.localMonitorOnly`, `EventHandler` alias | none |
| `AppzGlobalHotKeyManager.init()` (public convenience) | none |

Kept public on purpose (testable seams / forward compatibility); no access levels were changed.

## Commands

- `swift test --package-path shared/AppzKit` — full package suite.
- `swift build --package-path shared/AppzKit` — build all targets.
