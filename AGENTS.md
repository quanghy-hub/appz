# Appz Ecosystem

Monorepo for macOS utility apps sharing a unified foundation and UI design system.

## Entry Points & Packages
- `shared/AppzKit`: Core Swift Package (Foundation, Permissions, UI, HotKey).
- `monitor`: Menu bar network traffic & system stats monitor, per-process audio mixer.
- `tapmouse`: macOS trackpad & mouse gesture enhancer with virtual mapping engine.
- `text-z`: Floating panel utility for real-time OCR, screen translation, and dictation.
- `seek`: Minimal Spotlight-style app launcher (global hotkey → search bar for installed apps).

## Directory Roles
- `shared/`: Reusable packages and shared configs (`AppzKit/`, `Config/`, `scripts/`).
- `monitor/`, `tapmouse/`, `text-z/`, `seek/`: Standalone macOS apps generated via XcodeGen (`project.yml`).

## Essential Commands
- `make build-all`: Build all apps via XcodeGen & xcodebuild.
- `make test-all`: Run full test suites across all apps and packages.
- `make clean-all`: Wipe local Xcode projects and build caches.
- `make -C <app> build|test|run`: Run app-specific developer commands.

## UI Conventions
- Native control first (`List(.sidebar)`, `Form(.grouped)`, `Toggle`, `Picker`, `Slider`, `TabView`); custom views only when macOS has no equivalent, and then they need an accessibility label/value/action, a hit target of at least 24pt, and shared tokens.
- Settings windows use the shared scaffold (`AppzSettingsSplitLayout`, `AppzSettingsMetrics`) and `AppzPanelMetrics`; do not hardcode window sizes or spacing literals.
