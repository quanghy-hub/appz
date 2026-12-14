# TextZ

macOS menu bar utility for instant screen translation, OCR capture, Clipz clipboard history, and screen recording.

## Entry Points
- `Sources/TextZ/Main.swift`: Application startup and delegate configuration.
- `Sources/TextZ/AppDelegate.swift`: Menu bar item, panel lifecycle, and global hotkeys.
- `Sources/TextZ/UI/FlatPanelView.swift`: Floating translation panel and permission banners.
- `Sources/TextZ/Capture/PermissionManager.swift`: Screen Recording & Accessibility permission manager.

## Directory Roles
- `Sources/TextZ/Capture/` & `Tests/TextZTests/Capture/`: OCR, screen recording, screen capture service, accessibility/selection readers, permissions, pasteboard snapshots, and the clipboard monitor (`ClipboardManager`); `Tests/TextZTests/Clipboard/` covers the AppzKit clipboard history store (`ClipboardHistoryStore`) instead — there is no `Sources/TextZ/Clipboard/` folder.
- `Sources/TextZ/TranslationEngine/` & `Tests/TextZTests/TranslationEngine/`: Translation providers (Google, Youdao, MyMemory), exact-match offline phrasebook (`en ↔ vi`), and legacy model cleanup (`OfflineModelCleaner`).
- `Sources/TextZ/UI/` & `Tests/TextZTests/UI/`: Floating panels, settings views (shared `AppzSettingsSplitLayout` scaffold), permission window, and the Debug-only `UI/DevTools/` AI UI-debug capture panel (compiled out of Release).
- `Sources/TextZ/Utils/`: Small shared helpers (`RuntimeEnvironment`, `NSApplication` extensions).
- `Sources/TextZ/AppDelegate.swift`, `AppActionCoordinator.swift`, `AppHotKeyCoordinator.swift`, `AppHotKeyRegistrationPlan.swift`, `AppMenuBuilder.swift`: App wiring — menu bar item, injected action/hotkey providers, and hotkey registration plan (the AI UI-debug hotkeys/menu entry are `#if DEBUG` only).
- `Tests/TextZTests/TestDoubles/`: Test doubles and mock engines.

## Essential Commands
- `make build`: Build TextZ.app using xcodebuild.
- `make test`: Run complete unit test suite (TextZTests) via xcodebuild.
- `make run`: Build and launch TextZ app.
- `make generate`: Regenerate TextZ.xcodeproj using XcodeGen.
- `make format` / `make lint`: Format Swift code & lint with SwiftLint.
