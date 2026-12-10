# TranslatZ

macOS menu bar utility for instant screen translation, OCR capture, Clipz clipboard history, and screen recording.

## Entry Points
- `Sources/TranslatZ/Main.swift`: Application startup and delegate configuration.
- `Sources/TranslatZ/AppDelegate.swift`: Menu bar item, panel lifecycle, and global hotkeys.
- `Sources/TranslatZ/UI/FlatPanelView.swift`: Floating translation panel and permission banners.
- `Sources/TranslatZ/Capture/PermissionManager.swift`: Screen Recording & Accessibility permission manager.

## Directory Roles
- `Sources/TranslatZ/Capture/` & `Tests/TranslatZTests/Capture/`: OCR, screen recording, screen capture service, accessibility/selection readers, permissions, pasteboard snapshots, and the clipboard monitor (`ClipboardManager`); `Tests/TranslatZTests/Clipboard/` covers the AppzKit clipboard history store (`ClipboardHistoryStore`) instead — there is no `Sources/TranslatZ/Clipboard/` folder.
- `Sources/TranslatZ/TranslationEngine/` & `Tests/TranslatZTests/TranslationEngine/`: Translation providers (Google, Youdao, MyMemory), exact-match offline phrasebook (`en ↔ vi`), and legacy model cleanup (`OfflineModelCleaner`).
- `Sources/TranslatZ/UI/` & `Tests/TranslatZTests/UI/`: Floating panels, settings views (shared `AppzSettingsSplitLayout` scaffold), permission window, and the Debug-only `UI/DevTools/` AI UI-debug capture panel (compiled out of Release).
- `Sources/TranslatZ/Utils/`: Small shared helpers (`RuntimeEnvironment`, `NSApplication` extensions).
- `Sources/TranslatZ/AppDelegate.swift`, `AppActionCoordinator.swift`, `AppHotKeyCoordinator.swift`, `AppHotKeyRegistrationPlan.swift`, `AppMenuBuilder.swift`: App wiring — menu bar item, injected action/hotkey providers, and hotkey registration plan (the AI UI-debug hotkeys/menu entry are `#if DEBUG` only).
- `Tests/TranslatZTests/TestDoubles/`: Test doubles and mock engines.

## Essential Commands
- `make build`: Build TranslatZ.app using xcodebuild.
- `make test`: Run complete unit test suite (TranslatZTests) via xcodebuild.
- `make run`: Build and launch TranslatZ app.
- `make generate`: Regenerate TranslatZ.xcodeproj using XcodeGen.
- `make format` / `make lint`: Format Swift code & lint with SwiftLint.
