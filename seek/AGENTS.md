# Seek

macOS menu bar utility: a global hotkey (default ⌥Space) opens a minimal Spotlight-style search bar that finds installed apps and folders and launches them.

## Entry Points
- `Sources/Seek/Main.swift`: `@main` bootstrap, `AppInstanceGuard` single-instance check, `NSApplication` + `AppDelegate`.
- `Sources/Seek/AppDelegate.swift`: Menu bar item, hotkey wiring, panel toggle, settings window, permission callbacks.
- `Sources/Seek/UI/SearchPanelController.swift`: Floating search panel lifecycle, key monitor, input-source re-assert.
- `Sources/Seek/Search/SearchViewModel.swift`: Query state, app/folder results, selection, launch/reveal/copy actions.

## Directory Roles
- `Sources/Seek/Search/`: `AppScanner` + `AppMatcher` (app index and ranking), `FdIndexer` (bundled `fd`) with `FolderIndexer`/`FolderMatcher` fallback and `FolderEntry`, `PathFormatter` (shell quoting), `UsageStore`/`RecentStore`, `RunningApps`, `SearchViewModel`.
- `Sources/Seek/UI/`: Search panel, result views, key mapping (`SearchKeyCommand`), `PanelGeometry`, settings window, `ASCIIInputGuard` (ASCII input source while the panel is open).
- `Sources/Seek/Settings/`: `SeekSettings` (shortcut, smart paste toggle, folder roots, launch at login).
- `Sources/Seek/HotKey/`: `SeekHotKeyController` (AppzKit registrar/unregistrar seams) and `SpotlightConflict` (⌘Space check).
- `Sources/Seek/Paste/`: `SmartPasteController` + `SmartPasteRule` — in Zentty/Terminal, ⌘V with an image-only clipboard becomes ⌃V so CLIs (claude, pi, opencode) read the image; needs Accessibility.
- `Sources/Seek/Permissions/`: `PermissionManager` on the shared AppzPermissions coordinator (Accessibility item, permission window, granted callback).
- `Tests/SeekTests/`: Swift Testing suites (`import Testing`) for matcher, scanner, indexers, settings, view model, panel geometry, key mapping, smart paste, hotkey; shared doubles live in `Tests/SeekTests/Helpers/`.

## Essential Commands
- `make generate`: Regenerate `Seek.xcodeproj` from `project.yml` with XcodeGen.
- `make build`: Compile Seek.app only (no install).
- `make install`: Build, then copy Seek.app into `$(INSTALL_DIR)` (default `/Applications`).
- `make test`: Run `SeekTests` via xcodebuild (unhosted bundle, `CODE_SIGNING_ALLOWED=NO`).
- `make run`: Build, install and launch Seek.
- `make format` / `make lint-strict`: SwiftFormat, and SwiftFormat check + SwiftLint `--strict`.
- `make check`: Format, strict lint, tests and a Release compile.
