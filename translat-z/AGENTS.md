# TranslatZ

macOS menu bar utility for instant screen translation, OCR capture, Clipz clipboard history, and screen recording.

## Entry Points
- `Sources/TranslatZ/Main.swift`: Application startup and delegate configuration.
- `Sources/TranslatZ/AppDelegate.swift`: Menu bar item, panel lifecycle, and global hotkeys.
- `Sources/TranslatZ/UI/FlatPanelView.swift`: Floating translation panel and permission banners.
- `Sources/TranslatZ/Capture/PermissionManager.swift`: Screen Recording & Accessibility permission manager.

## Directory Roles
- `Sources/TranslatZ/Capture/` & `Tests/TranslatZTests/Capture/`: OCR, screen recording, accessibility text reader, and hotkeys.
- `Sources/TranslatZ/Clipboard/` & `Tests/TranslatZTests/Clipboard/`: Clipz clipboard history store, item factory, and disk persistence.
- `Sources/TranslatZ/TranslationEngine/` & `Tests/TranslatZTests/TranslationEngine/`: Translation providers (Google, Youdao, MyMemory), exact-match offline phrasebook (`en ↔ vi`), and legacy model cleanup (`OfflineModelCleaner`).
- `Sources/TranslatZ/UI/` & `Tests/TranslatZTests/UI/`: Floating panels, settings views, and permission window.
- `Tests/TranslatZTests/TestDoubles/`: Test doubles and mock engines.

## Essential Commands
- `make build`: Build TranslatZ.app using xcodebuild.
- `make test`: Run complete unit test suite (TranslatZTests) via xcodebuild.
- `make run`: Build and launch TranslatZ app.
- `make generate`: Regenerate TranslatZ.xcodeproj using XcodeGen.
- `make format` / `make lint`: Format Swift code & lint with SwiftLint.
