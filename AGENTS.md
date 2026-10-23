# Appz Ecosystem

Monorepo for macOS utility apps sharing a unified foundation and UI design system.

## Entry Points & Packages
- `shared/AppzKit`: Core Swift Package (Foundation, Permissions, UI, HotKey).
- `monitor`: Menu bar network traffic & system stats monitor, per-process audio mixer.
- `tapmouse`: macOS trackpad & mouse gesture enhancer with virtual mapping engine.
- `translat-z`: Floating panel utility for real-time OCR and screen translation.
- `seek`: Minimal Spotlight-style app launcher (global hotkey → search bar for installed apps).

## Directory Roles
- `shared/`: Reusable packages and shared configs (`AppzKit/`, `Config/`, `scripts/`).
- `monitor/`, `tapmouse/`, `translat-z/`, `seek/`: Standalone macOS apps generated via XcodeGen (`project.yml`).

## Essential Commands
- `make build-all`: Build all apps via XcodeGen & xcodebuild.
- `make test-all`: Run full test suites across all apps and packages.
- `make clean-all`: Wipe local Xcode projects and build caches.
- `make -C <app> build|test|run`: Run app-specific developer commands.
