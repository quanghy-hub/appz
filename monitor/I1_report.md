# JOB I1 Report

## Gate: `make format && make lint-strict && make test` → EXIT 0 ✅ (297 tests pass)

## Files Changed
- `Sources/Monitor-Z/ViewModels/MusicBlockerViewModel.swift` — added `accessibilityGrantedHook` injectable seam (default wires `PermissionManager.shared`); `cleanup()` skips `PermissionManager.shared` when seam was injected
- `Sources/Monitor-Z/ViewModels/MenuBarIconViewModel.swift` — added injectable `iconGenerator` closure and `debounceNanoseconds` parameter; `refreshIcon` calls injected generator instead of `MenuBarIconGenerator` directly

## New Files
- `Tests/Monitor-ZTests/ViewModels/MusicBlockerViewModelTests.swift` — 11 tests
- `Tests/Monitor-ZTests/ViewModels/MenuBarIconViewModelTests.swift` — 12 tests
- `Tests/Monitor-ZTests/TestDoubles/SystemMonitorTestDoubles.swift` — `FakeSystemStatsMonitor`, `FakeNetworkTraffic`, `FakeNetworkInterface` (shared doubles extracted from `SystemMonitorViewModelTests` pattern; that file was NOT edited)

## Claims

### I1a MusicBlockerViewModel
1. **(1) event updates status/hasError** — FIXED. `service.onEvent?(.ready)` → `vm.status == "Watching for Apple Music and iTunes"`. FAIL (0% coverage) → PASS (91.59%)
2. **(2) cleanup() stops service and clears hook** — FIXED. `monitor.stopCallCount > stopCountBeforeCleanup` after `cleanup()`. PASS
3. **(3) saveReplacement**: valid app bundle → `.success`, invalid path → `.failure`, empty string → `replacement == ""` + `.success`. PASS
4. **(4) isEnabled/replacement changes call service methods** — FIXED. `isEnabled=true` → `monitor.startCallCount` increases; `replacement="/not/valid"` → `.failed` event after 100 ms debounce. PASS

### I1b MenuBarIconViewModel
- Icon regenerated on menuText, cpuUsage, ramUsage, batteryLevel, batteryIsCharging, batteryHasBattery, settings changes: PASS (each test verifies `counter.count > countBefore`)
- NOT regenerated when signature identical: PASS (`counter.count == countAfterInit` after same value set)
- Battery bar not requested when `batteryHasBattery==false` even with `showBatteryBar=true` (E1): PASS (`capturedShowBattery == false`)
- Rapid changes coalesce (≤2 extra calls for 5 rapid changes with 50ms debounce): PASS
- `cleanup()` cancels pending task (500ms debounce, cancel after <100ms, generator not called): PASS

## Coverage
- `MusicBlockerViewModel.swift`: **91.59%** (98/107 lines) — above 85% ✅
- `MenuBarIconViewModel.swift`: **87.23%** (123/141 lines) — above 85% ✅

## NEEDS
None — all required seams were added to owned files only.

## Open Issues
None.
