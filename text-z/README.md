# TextZ

TextZ is a powerful, modern, and lightweight macOS utility designed to streamline your translation and clipboard workflow. Built entirely in Swift with SwiftUI and AppKit, it runs efficiently in the background, providing quick access to translation tools, OCR, and clipboard history right from your fingertips.

## Key Features

- **Global Shortcuts**: Trigger translation, screen capture, and clipboard history from anywhere in macOS using customizable global hotkeys.
- **Multiple Translation Engines**: Support for Google Translate, Youdao, and MyMemory. Swap engines on the fly.
- **Screen Capture Translation & OCR**: Instantly translate text from images on your screen or extract text using on-device OCR (Optical Character Recognition).
- **Clipboard History (ClipZ)**: A built-in clipboard manager that remembers your copied text, images, and files. Easily search, pin, or quickly paste snippets.
- **Hover & Selection Translate**: Quickly translate selected text or text under your cursor with a single keystroke.
- **Seamless UI**: Floating panels that stay out of your way and appear instantly when needed. Fast, native, and customizable.

## Key Features (v1.1)

- **Offline Phrasebook**: Instant exact-match offline phrasebook for common phrases (`en ↔ vi`). Exact matches are translated immediately offline; all other queries route directly to the active online engine without delay.
- **Clipboard History (ClipZ)**: Remembers text, images, files with dedup via SHA256, pin/unpin, limit enforcement, atomic manifest + orphan cleanup.

## Architecture & Code Quality (v1.1 — 9+ improvements)

TextZ follows modern macOS development practices:
- Built with **Swift 6 Concurrency** and `@MainActor` for thread-safe UI updates + `Sendable` models.
- Uses **SwiftUI + AppKit** floating panels (`FlatPanel`, `ClipboardPanel`) with `PanelFrameClamping` shared helper.
- **Single Responsibility**: `AppSettings` isolated, `TranslationManager` with offline phrasebook exact matching, `TranslationPanelNotifier` typed Combine `triggerSubject` for translation requests, `NotificationCenter` for hover state.
- **Design Tokens**: `UI/UIConstants.swift` centralizes panel sizes, opacities, fonts, timings (eliminates 100+ magic numbers).
- **Deduplication**: shared `pngData` helper, `PanelFrameClamping`, `ShortcutRowView`.
- **Security**: Keychain for Youdao creds, `PrivacyInfo.xcprivacy`, `project.yml`/`Info.plist` declare `LSUIElement`, `CFBundleURLTypes textz://`, and the microphone/speech-recognition usage descriptions.
- **Localization**: `Resources/Localizable.xcstrings` (en/vi) via `L10n.string(...)`.
- **Accessibility**: Labels for `CustomSegmentedPicker`, `CapsuleSlider` (adjustable), `ShortcutRecorderView`, filter pills, editors.
- **Clean Code**: No `force_cast` without guard, `URL(string:)!` guarded, `FlatPanelView` cancels tasks on disappear, `ClipboardHistoryDiskStore` documented `@unchecked Sendable`.
- **Tests**: Comprehensive unit test coverage across translation engines, routing, phrasebook, and clipboard.

## Requirements
- macOS 14.4 or later
- Xcode 16 or later

## Installation & Build

1. `make generate` (regenerates the Xcode project via XcodeGen from `project.yml`).
2. Open `TextZ.xcodeproj` and select `TextZ` scheme.
3. Build and Run (`Cmd + R`). Or CLI: `make check` (format → lint → build → test).

*(Permissions on first launch: Accessibility for text capture, Screen Recording for OCR — Info.plist now shows proper usage descriptions.)*

## Setting up Translation Engines

- **Google Translate / MyMemory**: Built-in, no key.
- **Youdao**: Preferences → API Settings → App ID & Key (Keychain).
- **Offline Phrasebook (en↔vi)**: Built-in instant exact matching for common phrases (e.g. `hello world → xin chào thế giới`). Automatically used when offline translation is enabled, falling back seamlessly to online engines for other text.

## Contributing

Contributions are welcome! If you find bugs or want to add new translation engines or features, feel free to open an issue or submit a pull request.

## License

TextZ is released under the MIT License. See the LICENSE file for details.
