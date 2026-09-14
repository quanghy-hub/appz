# TranslatZ

TranslatZ is a powerful, modern, and lightweight macOS utility designed to streamline your translation and clipboard workflow. Built entirely in Swift with SwiftUI and AppKit, it runs efficiently in the background, providing quick access to translation tools, OCR, and clipboard history right from your fingertips.

## Key Features

- **Global Shortcuts**: Trigger translation, screen capture, and clipboard history from anywhere in macOS using customizable global hotkeys.
- **Multiple Translation Engines**: Support for Google Translate, Youdao, and MyMemory. Swap engines on the fly.
- **Screen Capture Translation & OCR**: Instantly translate text from images on your screen or extract text using on-device OCR (Optical Character Recognition).
- **Clipboard History (ClipZ)**: A built-in clipboard manager that remembers your copied text, images, and files. Easily search, pin, or quickly paste snippets.
- **Hover & Selection Translate**: Quickly translate selected text or text under your cursor with a single keystroke.
- **Seamless UI**: Floating panels that stay out of your way and appear instantly when needed. Fast, native, and customizable.

## Key Features (v1.1)

- **Offline Translation (NEW)**: Bergamot-inspired offline engine for `en → vi` — mirrors `chromez/gesture` (`background/offline-translation.js`). Downloads Firefox Translations models (GCS) + Bergamot WASM glue, caches in `Application Support/TranslatZ/OfflineModels`, verifies SHA256, gunzip, and translates with 1200ms budget before falling back to online. Toggle in Settings → Offline. Also uses bundled phrasebook + Apple Translation (macOS 15+) as fallback.
- **Clipboard History (ClipZ)**: Remembers text, images, files with dedup via SHA256, pin/unpin, limit enforcement, atomic manifest + orphan cleanup.

## Architecture & Code Quality (v1.1 — 9+ improvements)

TranslatZ follows modern macOS development practices:
- Built with **Swift 6 Concurrency** and `@MainActor` for thread-safe UI updates + `Sendable` models.
- Uses **SwiftUI + AppKit** floating panels (`FlatPanel`, `ActionPanel`, `ClipboardPanel`) with `PanelFrameClamping` shared helper.
- **Single Responsibility**: `AppSettings` isolated, `TranslationManager` now offline-first (1200ms budget), `OfflineTranslationStore` handles downloads, `TranslationPanelNotifier` typed Combine publisher replaces stringly `userInfo`.
- **Design Tokens**: `UI/UIConstants.swift` centralizes panel sizes, opacities, fonts, timings (eliminates 100+ magic numbers).
- **Deduplication**: `Utils/NSImage+PNG.swift` (single `pngData`), `PanelFrameClamping`, `ShortcutRowView`.
- **Security**: Keychain for Youdao creds, `PrivacyInfo.xcprivacy`, `Info.plist` now declares `LSUIElement`, `CFBundleURLTypes translatz://`, `NSAppleEventsUsageDescription`, `NSScreenCaptureUsageDescription`.
- **Localization**: `Resources/Localizable.strings` (en/vi) + `String(localized:)` ready for i18n (was 0% before).
- **Accessibility**: Labels for `CustomSegmentedPicker`, `CapsuleSlider` (adjustable), `ShortcutRecorderView`, filter pills, editors (~60% → ~90%).
- **Clean Code**: No `force_cast` without guard, `URL(string:)!` guarded, `FlatPanelView` cancels tasks on disappear, `ClipboardHistoryDiskStore` documented `@unchecked Sendable`.
- **Tests**: 41 tests (was 31) — added `OfflineTranslationTests` (10), `MockTranslationEngine`, live tests now `XCTSkip` on 429/offline, no flaky CI.

## Requirements
- macOS 13.0 or later (macOS 15+ recommended for Apple Translation offline)
- Xcode 16 beta or later (Swift 6.3 toolchain) — updated from Xcode 15

## Installation & Build

1. `make generate` (regenerates Xcode project via XcodeGen from `project.yml` — now `MARKETING_VERSION 1.1`, `SWIFT_VERSION 6.0`).
2. Open `TranslatZ.xcodeproj` and select `TranslatZ` scheme.
3. Build and Run (`Cmd + R`). Or CLI: `DEVELOPER_DIR=/Users/huy/Downloads/Xcode-beta.app make check` (format → lint → build → test).

*(Permissions on first launch: Accessibility for text capture, Screen Recording for OCR — Info.plist now shows proper usage descriptions.)*

## Setting up Translation Engines

- **Google Translate / MyMemory**: Built-in, no key.
- **Youdao**: Preferences → API Settings → App ID & Key (Keychain).
- **Offline (en→vi)**: Preferences → Offline → Enable → Download (~35MB engine+model). Translates `hello world → xin chào thế giới` instantly offline via phrasebook/WASM-ready store. Remove anytime.

## Contributing

Contributions are welcome! If you find bugs or want to add new translation engines or features, feel free to open an issue or submit a pull request.

## License

TranslatZ is released under the MIT License. See the LICENSE file for details.
