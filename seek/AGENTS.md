# Seek

macOS menu bar utility: a global hotkey opens a minimal Spotlight-style search bar that finds installed apps and launches them.

## Entry Points
- `Sources/Seek/Main.swift`: Application startup and delegate configuration.
- `Sources/Seek/AppDelegate.swift`: Menu bar item, panel toggle, global hotkey wiring, and settings window.
- `Sources/Seek/UI/SearchPanelController.swift`: Floating search panel lifecycle.
- `Sources/Seek/Search/AppScanner.swift`: Installed-app discovery for the search index.

## Directory Roles
- `Sources/Seek/Search/`: App scanning, matching, launch usage counts, running apps list, search view model.
- `Sources/Seek/UI/`: Search panel, result views, settings window.
- `Sources/Seek/Settings/`: Persisted shortcut and launch at login.
- `Sources/Seek/HotKey/`: Global shortcut registration and Spotlight ⌘Space conflict check.
- `Sources/Seek/Paste/`: SmartPaste — in Zentty/Terminal, ⌘V with an image-only clipboard becomes ⌃V so CLIs (claude, pi, opencode) read the image; needs Accessibility.
- `Sources/Seek/Permissions/`: `PermissionManager` on the shared AppzPermissions coordinator (Accessibility item, permission window, granted callback).
- `Tests/SeekTests/`: Swift Testing suites (AppMatcher, AppScanner, SeekSettings, RunningApps, SearchViewModel, SmartPasteRule), flat layout.

## Folder search
Typing a query starting with "/" enters folder mode: `SearchViewModel.isFolderMode` is true, `folderResults` is populated by `FolderMatcher`, and `SearchView` renders `FolderRow` items with a copy button. ⌘C / ⌘⇧C (intercepted by `SearchKeyCommand.copyPath`) copy the path or its shell-quoted form; the panel stays open. Scan storms are prevented: `isFolderIndexing` is published and non-forced rescans return false while a scan is in-flight. `folderRefreshInterval` (default 60 s) is a separate init parameter from `minRefreshInterval` (10 s). `AppDelegate` wires `folderRootsProvider` from `SeekSettings.folderRoots` and subscribes to `settings.$folderRoots` to call `foldersRootsChanged()`.

## Essential Commands
- `make build`: Build Seek.app using xcodebuild.
- `make test`: Run unit test suite (SeekTests) via xcodebuild.
- `make run`: Build and launch Seek app.
- `make generate`: Regenerate Seek.xcodeproj using XcodeGen.
- `make format` / `make lint`: Format Swift code & lint with SwiftLint.
- `make check`: Run format, lint, test, and build in sequence.
