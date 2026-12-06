# Seek

Minimal Spotlight-style launcher for macOS. A global hotkey (default **⌥Space**) drops down a floating
search panel; type to filter installed apps, press Return to launch. Queries starting with `/` switch
to folder search.

Seek runs as an `LSUIElement` agent: no Dock icon, only a menu bar item, the search panel and a
settings window.

## Features

- **App search** — indexes the standard application roots (`/Applications`, `/Applications/Utilities`,
  `/System/Applications`, `/System/Applications/Utilities`, `~/Applications`), ranks matches with
  `AppMatcher`, and biases the list with recent picks (`RecentStore`) and launch counts (`UsageStore`).
  Running apps are marked (`RunningApps`).
- **Folder search** — a query starting with `/` searches the configured folder roots (defaults:
  `~/data`, `~/repo`, `~/Desktop`, `~/Documents`, `~/Downloads`).
  Uses the **bundled** `fd` (`FdIndexer`); see [Bundled fd](#bundled-fd). A build without the
  bundled binary fails at build time and, if it somehow runs, reports "fd is not bundled" in the
  panel instead of silently crawling the tree. Roots are managed in Settings (add/remove,
  subdirectory de-duplication).
- **Path mode** — in folder results, ⌘C copies the selected path shell-quoted (⇧⌘C copies it
  unquoted), ⌘Return reveals the item in Finder, Return opens it. In app results ⌘Return reveals the
  app bundle in Finder.
- **Smart paste** — in supported terminals (Zentty, Terminal.app), ⌘V becomes ⌃V when the clipboard
  holds an image and no text, so CLIs such as `claude`, `pi` or `opencode` receive the image. Toggleable
  in Settings (on by default).
- **Input-source guard** — while the panel is visible the keyboard is switched to an ASCII-capable
  layout (and restored on dismiss), so shortcuts and queries are not swallowed by an IME.
- **Shortcut handling** — the shortcut is recorded in Settings, can be disabled, and Seek warns when the
  chosen shortcut collides with Spotlight (⌘Space) or fails to register.

## Requirements

- **macOS 14.4 or later**
- **Xcode 16 or later** (Swift 6 language mode)
- **XcodeGen** (`brew install xcodegen`) — `Seek.xcodeproj` is generated from `project.yml`
- **No `fd` install required** — a pinned, universal `fd` is vendored into `Seek.app` by
  `scripts/vendor-fd.sh` (see [Bundled fd](#bundled-fd)). CI must run that script before building.

## Bundled fd

Folder search shells out to [`fd`](https://github.com/sharkdp/fd), which is **vendored**, not
installed: Seek never looks at `PATH`, Homebrew or `/usr/local/bin` at runtime, and there is no
silent fallback to the slow in-process scan.

| | |
| --- | --- |
| Version | **10.5.2** (`v10.5.2`), pinned in `Resources/fd-manifest.json` |
| Artifact | `Resources/bin/fd` — universal Mach-O, `arm64` + `x86_64`, 6 264 176 bytes |
| SHA256 | `005e4bddb8e57cc03ff73edb460f683604e2327dc2663093435c89c77389e088` |
| Provenance | official release tarballs `fd-v10.5.2-{aarch64,x86_64}-apple-darwin.tar.gz`, merged with `lipo` |
| Licence | MIT (or Apache-2.0) — `Resources/ThirdPartyNotices/` |

`Resources/fd-manifest.json` pins the version plus the SHA256 of each release archive, of each
extracted slice and of the resulting universal binary; `Resources/ThirdPartyNotices/` carries the
upstream licences and the provenance note. Both are committed.

The **binary is not committed** (it is ~6 MB and `Resources/bin/.gitignore` excludes it). The
manifest is: re-vendoring the pinned version reproduces the binary byte-for-byte, and the vendor
script refuses to proceed when a checksum differs.

### Fetch / verify

```bash
seek/scripts/vendor-fd.sh 10.5.2    # download + lipo + checksum, writes Resources/bin/fd
seek/scripts/vendor-fd.sh --verify  # offline: version + per-slice + universal checksums + `fd --version`
```

`--verify` is also run by the `Embed fd` build phase, which then installs the binary as
`Seek.app/Contents/MacOS/fd` (resolved by `FdLocator` from `Bundle.main`, auxiliary executable
first). **CI must run `scripts/vendor-fd.sh 10.5.2` before `make build`** — the build fails with an
explicit message when `Resources/bin/fd` is missing, and `SEEK_SKIP_FD_EMBED=1` is the only
(local-dev) way to build without it. A build made that way reports "fd is not bundled" in the panel
instead of hiding the problem behind the native scan; set `SEEK_ALLOW_FD_FALLBACK=1` at run time if
you explicitly want the slow in-process walk during development.

### Updating fd

1. Pick the new tag, then run `scripts/vendor-fd.sh <version>`; it downloads both slices, prints the
   new checksums and rewrites `Resources/fd-manifest.json` (version bump path).
2. Re-run `scripts/vendor-fd.sh <version>` once more — it must now verify instead of rewriting, which
   proves the output is reproducible.
3. Update the version/hashes in `Resources/ThirdPartyNotices/README.md` and the table above.
4. `make -C seek test` (packaging tests assert manifest ↔ binary path/name/checksums).
5. Commit the manifest + notices, **not** the binary.

## Build & test

```bash
make generate  # regenerate Seek.xcodeproj from project.yml
make build     # compile Seek.app (does not install)
make install   # build, then copy Seek.app into $(INSTALL_DIR) (default /Applications)
make run       # build, install, launch
make test      # SeekTests via xcodebuild (unhosted bundle)
make lint-strict  # swiftformat --lint + swiftlint --strict
make check     # format, strict lint, tests and a Release compile
```

## Permissions

Seek asks for a single permission: **Accessibility**, used by the SmartPaste event tap that rewrites
⌘V to ⌃V. Without it the panel still searches and launches apps; only SmartPaste is disabled. The
permission window is reachable from the menu bar item and from Settings.

## File layout

```text
Sources/Seek/
  Main.swift                 @main / NSApplication bootstrap + single-instance guard
  AppDelegate.swift          Menu bar item, hotkey wiring, panel + settings + permissions
  HotKey/                    SeekHotKeyController (AppzKit registrar seam), Spotlight conflict check
  Search/                    AppScanner, AppMatcher, FolderIndexer, FdIndexer, FolderMatcher,
                             SearchViewModel, UsageStore, RecentStore, RunningApps, PathFormatter
  UI/                        SearchPanelController, SearchView, SearchTextField, SearchKeyCommand,
                             PanelGeometry, SettingsView/SettingsWindowController, ASCIIInputGuard
  Paste/                     SmartPasteController (event tap) and SmartPasteRule
  Settings/                  SeekSettings (shortcut, smart paste, folder roots, launch at login)
  Permissions/               PermissionManager on the shared AppzPermissions coordinator
Tests/SeekTests/             Swift Testing suites (matchers, scanner, view model, smart paste, hotkey…)
Resources/
  fd-manifest.json           pinned fd version + per-arch/per-universal SHA256 (committed)
  bin/fd                     vendored universal fd (gitignored; scripts/vendor-fd.sh writes it)
  ThirdPartyNotices/         fd licences + provenance note, copied into the app bundle
scripts/vendor-fd.sh         fetch / verify the pinned fd release
project.yml                  XcodeGen spec (targets, fd embed step)
```
