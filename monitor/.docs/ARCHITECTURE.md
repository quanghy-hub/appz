# Monitor-Z Architecture

This document provides a high-level overview of the Monitor-Z architecture, outlining how its core components interact to provide system stats and audio control through a macOS menu bar UI.

## App Lifecycle

```text
macOS -> MonitorZApp (@main, composition root)
           |
           +-- enforceSingleInstance()
           +-- makeContainer() -> SettingsViewModel, SystemMonitorViewModel,
           |                      AudioMixerViewModel, MusicBlockerViewModel, MenuBarIconViewModel
           v
     MenuBarExtra (SwiftUI, .menuBarExtraStyle(.window))
           |
           +-- MenuContentView (environmentObjects)
           +-- onChange(interval/unit) -> SystemMonitorViewModel.startPolling()
           v
     Event Loop (Task.sleep polling + user actions)
```

## Layer Architecture

The application follows a clear separation of concerns, structured into Views, ViewModels, Services, and Models.

```text
+-----------------------+      +-----------------------+
|        Views          |      |      Models           |
|  (MenuContentView,    |      | (AudioMixerItem,      |
|   AudioMixerSection)  |      |  NetTrafficStat,      |
+-----------------------+      |  BatteryInfo)         |
            |                  +-----------------------+
            v                              ^
+-----------------------+                 |
|   ViewModels          |-----------------+
|  (@MainActor           |
|   ObservableObject)   |
|  SystemMonitorVM      |
|  AudioMixerVM         |
|  MusicBlockerVM       |
|  SettingsVM           |
|  MenuBarIconVM        |
+-----------------------+
            |
            v
+-----------------------+
|      Services         |
| (actors & MainActors) |
|  SystemStatsMonitor   | actor - Mach/IOKit
|  NetTrafficStatReceiver| actor - getifaddrs
|  NetworkInterfaceManager| actor - SCDynamicStore, cached 10s
|  AudioSessionCatalog  | actor (+MainActor hop for AppKit)
|  ProcessVolumeEngine  | @MainActor + DispatchQueue (CoreAudio tap)
|  BrowserAudioController| Sendable - AppleScript (Task.detached)
|  MusicBlockerService  | @MainActor - NSWorkspace observer
|  AutoLaunchManager    | SMAppService wrapper
+-----------------------+
```

## Concurrency Model

Concurrency relies on Swift's modern concurrency features:

- **`@MainActor`**: All ViewModels (`SystemMonitorViewModel`, `MenuBarIconViewModel`, etc.) and `MusicBlockerService`, `ProcessVolumeEngine` are bound to MainActor. Ensures UI updates, menu bar icon refresh, and `NSWorkspace`/`NSEvent` access are main-thread safe.
- **`actor`**: `SystemStatsMonitor`, `NetTrafficStatReceiver`, `NetworkInterfaceManager`, `AudioSessionCatalog` are actors providing thread-safe isolation for `sysctl`, `getifaddrs`, `SCDynamicStore`, and CoreAudio APIs.
- **`Task` + `Task.sleep`**: `SystemMonitorViewModel.startPolling` drives the update loop via structured concurrency (`Task { @MainActor [weak self] in while !cancelled { ... try await Task.sleep } }`). Replaces the legacy `DispatchSourceTimer`. Proper cancellation via `pollingTask?.cancel()`.
- **`Task.detached`**: `BrowserAudioController.run(script:)` offloads blocking `osascript` IPC to `Task.detached(priority: .userInitiated)` to prevent main stalls.
- **`DispatchQueue`**: `ProcessVolumeEngine` uses a dedicated `DispatchQueue(label: "process-volume")` for CoreAudio renderer creation (which blocks), then hops back to `DispatchQueue.main`. `OsaScriptRunner` uses readability handlers to avoid pipe deadlocks.

### Key Concurrency Safeguards

- **Actor hop for AppKit**: `AudioSessionCatalog.audioOutputSessions()` and `BrowserAudioController.isRunning(bundleID:)` hop to `MainActor` for `NSRunningApplication`/`NSWorkspace` access.
- **Deinit safety**: ViewModels use `cleanup()` pattern and best-effort `DispatchQueue.main.async { task.cancel() }` in deinit to respect MainActor isolation under Swift 6.
- **Debouncing**: `MenuBarIconViewModel` (80ms) and `AudioMixerViewModel` (150ms) debounce slider/window updates to avoid thrashing.

## Data Flow

1. **Task.sleep Trigger**: `SystemMonitorViewModel.pollingTask` wakes at the configured interval (1s/2s/5s/10s/30s).
2. **Service Request**: Timer callback `await`s actor services (`NetworkInterfaceManager.getPrimaryInterface`, `NetTrafficStatReceiver.getSpeed`, `SystemStatsMonitor.getCPUUsage/RAM/Battery`).
3. **System Call**: Actors perform low-level calls (`getifaddrs`, `host_processor_info`, `IOPSCopyPowerSources`, `SCDynamicStoreCopyValue`, CoreAudio) isolated from main.
4. **State Update**: Results route back to `@MainActor` to update `@Published` properties.
5. **View Re-render**: SwiftUI re-renders `MenuBarExtra` icon and `MenuContentView` via `objectWillChange` + Combine pipelines. Icon generation uses signature deduplication to avoid redundant `NSImage` allocations.

## Key Design Decisions

- **LSUIElement App**: Pure menu bar with no Dock icon (`Info.plist: LSUIElement = true`).
- **`nettop` Avoidance**: Interface-level stats (`getifaddrs` + `if_data.ifi_ibytes/obytes`) for battery-friendly rates; handles `UInt32` wrap-around with `+1` correction and prunes vanished interfaces.
- **CoreAudio Process Taps**: Per-app volume via `AudioHardwareCreateProcessTap` (macOS 14.4+) + aggregate device + `vDSP_vsmul` IOProc. `GainState` uses `os_unfair_lock` for real-time thread safety.
- **Declarative SwiftUI**: `MenuBarExtra` + `MenuContentView` replaces AppKit `NSStatusItem`/`NSMenu`.
- **Protocol-based DI**: `SystemStatsProviding`, `NetworkTrafficProviding`, `AudioSessionProviding`, `AppleScriptRunning` enable mocking and testing.
- **Security**: `Sources/Monitor-Z/Monitor-Z.entitlements` is an empty `<dict/>` — it does **not** declare `com.apple.security.cs.allow-unsigned-executable-memory`; add that key there if the CoreAudio tap needs it under the hardened runtime. `Info.plist` and `project.yml` declare `NSAppleEventsUsageDescription` for the Safari/Chrome AppleScript volume control. Replacement app launch validates file existence before opening.
