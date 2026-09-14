# Monitor-Z Architecture & Coding Guidelines

## 1. Concurrency & Actor Isolation
- System metric collectors (`SystemStatsMonitor`, `NetTrafficStatReceiver`, `NetworkInterfaceManager`) must remain `actor`s to isolate low-level Mach, IOKit, `getifaddrs`, and `SCDynamicStore` calls from the main thread.
- All ViewModels (`SystemMonitorViewModel`, `AudioMixerViewModel`, `MenuBarIconViewModel`, `SettingsViewModel`) and UI components are strictly `@MainActor`.
- Never mutate actor-isolated properties synchronously from outside the actor; provide actor methods or explicit initializers.
- Offload long-running or blocking scripts (e.g. `NSAppleScript`) via `Task.detached(priority: .userInitiated)` to avoid blocking the main UI thread.

## 2. CoreAudio & Audio Safety
- Process audio tap management (`ProcessVolumeEngine`) runs on a dedicated queue with `os_unfair_lock` protecting gain state for real-time safety.
- Volume values must always be clamped via `ProcessVolumeEngine.clamp(_:)` within `[0.0, 2.0]`.

## 3. Permissions & System Integration
- Permission checks (`Accessibility`, `Automation`) are centralized in `PermissionManager.shared`.
- Always provide direct deep links to macOS System Settings:
  - Accessibility: `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`
  - Automation: `x-apple.systempreferences:com.apple.preference.security?Privacy_Automation`
- Maintain live polling (0.8s) while the permission sheet is displayed so permission grants are recognized immediately without restarting the app.
- Follow macOS HIG: monochrome template icons in the menu bar, native vibrancy, and descriptive badges.

## 4. Verification Workflow
- Fast unit tests: `make test` (runs full Swift Testing suite across models, services, view models).
- Universal build: `make build` (compiles arm64 + x86_64 release bundle to `dist/Monitor-Z.app`).
- App launch: `make run` (runs the built application).
