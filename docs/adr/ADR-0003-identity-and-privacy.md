# ADR-0003: App identity, deployment target, privacy manifests, and entitlements

- Status: Accepted
- Date: 2026-12-01

## Context

The four apps grew independently, so the shared build/identity surface is inconsistent:

| App | Bundle ID (current) | `bundleIdPrefix` | Other identity bits |
| --- | --- | --- | --- |
| Monitor-Z | `com.elegracer.monitor-z` | `com.elegracer` | `PRODUCT_MODULE_NAME: NetSpeedMonitor` |
| TapMouse | `com.tapmouse.TapMouse` | `com.tapmouse` | test/tool IDs repeat the app name |
| Translat-Z | `com.best.translatz` | `com.best` | `CFBundleURLName: com.best.translatz` |
| Seek | `com.best.seek` | `com.best` | shares `com.best` with Translat-Z |

Deployment targets were 14.0 for TapMouse/Translat-Z/Seek and 14.4 for Monitor-Z; the shared XcodeGen
base and both SwiftPM packages still said 14.0. Only Translat-Z shipped a `PrivacyInfo.xcprivacy`.
Monitor-Z and TapMouse carried empty `.entitlements` dicts.

Renaming bundle IDs is **not** a cosmetic change on macOS: the bundle ID is part of the app's identity
for preferences (`UserDefaults` domain), Keychain item ACLs, TCC grants (Accessibility, Input
Monitoring, Screen Recording, Automation), `SMAppService` login items, LaunchServices URL handlers,
and saved state. A silent rename therefore loses settings, credentials, and permissions. This ADR
implements everything else now and records a migration plan for a later, deliberate rename.

## Decision

### 1. Deployment target: macOS 14.4 everywhere

- All four `project.yml` targets (apps, test bundles, and TapMouseCore/Checks) use
  `deploymentTarget: "14.4"`.
- `shared/Config/xcodegen-base.yml` sets `MACOSX_DEPLOYMENT_TARGET: "14.4"`.
- `shared/AppzKit/Package.swift` and `translat-z/Package.swift` use `.macOS("14.4")` (SwiftPM has no
  `.v14_4` constant; the string initializer is the point-release form).
- README/CONTRIBUTING/architecture/AppzKit docs now say 14.4.
- Monitor-Z needs 14.4 for `AudioHardwareCreateProcessTap`; the other apps follow the shared floor so
  AppzKit is built and tested against one minimum.

### 2. Privacy manifests

Each app bundle ships a `PrivacyInfo.xcprivacy`. Every manifest declares
`NSPrivacyTracking = false`, `NSPrivacyTrackingDomains = []`, `NSPrivacyCollectedDataTypes = []`, and
only the required-reason APIs that the app (including statically linked AppzKit) actually calls.
AppzKit was checked separately: it does not use UserDefaults, file timestamps, boot time, or disk
space APIs.

| App | Manifest | Declared API (reason) | Evidence |
| --- | --- | --- | --- |
| Monitor-Z | `monitor/Sources/Monitor-Z/Resources/PrivacyInfo.xcprivacy` | UserDefaults (`CA92.1`) | `ViewModels/SettingsViewModel.swift:5,29-38` (`@AppStorage`), `Services/AudioVolumePreferenceStore.swift:24` |
| TapMouse | `tapmouse/Sources/TapMouse/Resources/PrivacyInfo.xcprivacy` | FileTimestamp (`C617.1`), SystemBootTime (`35F9.1`), UserDefaults (`CA92.1`) | `TapMouseCore/ConfigStore.swift:488,492` (backup modification dates), `NativeLookUpSuppressor.swift:93` (`systemUptime` watchdog), `NativeTrackpadPreferenceGuard.swift:47,57` |
| Translat-Z | `translat-z/Sources/TranslatZ/Resources/PrivacyInfo.xcprivacy` | FileTimestamp (`C617.1`), UserDefaults (`CA92.1`) | `Capture/ScreenRecordingService.swift:134` and `Clipboard/ClipboardHistoryDiskStore+Images.swift:153` (file metadata), `TranslationEngine/TranslationSettingsStore.swift:7` |
| Seek | `seek/Sources/Seek/Resources/PrivacyInfo.xcprivacy` | FileTimestamp (`C617.1`), UserDefaults (`CA92.1`) | `Search/FdLocator.swift:150` (metadata of the bundled `fd`), `Search/RecentStore.swift:11`, `Search/UsageStore.swift:20`, `Settings/SeekSettings.swift:53`, `HotKey/SpotlightConflict.swift:12` |

Reason codes: `C617.1` = metadata of files inside the app container/bundle; `35F9.1` = elapsed time
between in-app events; `CA92.1` = app's own defaults. Disk-space APIs are **not** declared because no
app calls `statfs`/`fstatfs`/`volumeAvailableCapacity*`/`attributesOfFileSystem`. Translat-Z's old
`SystemBootTime` declaration was removed: `systemUptime` appeared only in its test target, not in the
shipped app. Seek also reads the system `com.apple.symbolichotkeys` domain to warn about Spotlight
conflicts; Apple has no separate reason code for reading a system preference domain, so the same
UserDefaults category/reason is declared.

### 3. Entitlements

- **Monitor-Z keeps an entitlements file**, now with the minimal key
  `com.apple.security.automation.apple-events = true`. The app runs with the hardened runtime
  (`shared/Config/Signing.xcconfig`) and sends Apple Events to Safari/Chrome via `NSAppleScript`
  (`Services/AppleScriptRunner.swift:340`) and `AEDeterminePermissionToAutomateTarget`
  (`Services/PermissionManager.swift:216,239`). Hardened runtime blocks Apple Events without this
  entitlement; `NSAppleEventsUsageDescription` only supplies the TCC prompt text.
- **TapMouse's empty entitlements file was deleted** together with its `project.yml` reference.
  `CGEvent.tapCreate` (`EventTapController.swift:220`) and trackpad access are TCC-gated
  (Accessibility/Input Monitoring); they need no entitlement when the app is not sandboxed.
- **Seek and Translat-Z need no entitlements.** Seek's SmartPaste event tap is TCC-gated only.
  Translat-Z uses the Keychain for its own items (no `keychain-access-groups` sharing) and receives
  its own `translatz://` Apple Event; it sends no Apple Events to other apps.
- No app is sandboxed, so no `com.apple.security.app-sandbox` or sandbox-only device entitlements are
  added. All builds must still succeed with `CODE_SIGNING_ALLOWED=NO`; entitlements are skipped
  entirely in that mode.

### 4. Bundle IDs are not renamed in this change

Target namespace: **`com.quanghy.appz.*`**

| App | Future ID | Future test/tool IDs |
| --- | --- | --- |
| Monitor-Z | `com.quanghy.appz.monitor` | `com.quanghy.appz.monitor.tests` |
| TapMouse | `com.quanghy.appz.tapmouse` | `com.quanghy.appz.tapmouse.core`, `.core-checks`, `.core.tests`, `.app.tests` |
| Translat-Z | `com.quanghy.appz.translatz` | `com.quanghy.appz.translatz.tests` |
| Seek | `com.quanghy.appz.seek` | `com.quanghy.appz.seek.tests` |

`CFBundleURLName` moves to `com.quanghy.appz.translatz`; the `translatz` URL scheme stays (it is
user-visible, not identity). `PRODUCT_MODULE_NAME: NetSpeedMonitor` stays until a separate module
rename; it is not part of the app identity and renaming it would touch imports and tests.

#### Migration plan (concrete, ordered)

0. **Inventory (no identity change).** Freeze the list of persisted keys per app:
   UserDefaults keys in Monitor-Z, TapMouse, Translat-Z, Seek; the Keychain service/account used by
   `TranslationCredentialStore`; whether LaunchAtLogin is enabled; the TCC permissions each app uses.
   Add an `AppIdentityMigration` helper to `AppzFoundation` with old/new IDs injected per app and
   unit tests against throwaway defaults suites.
1. **Dual-read/import on first launch of the new ID.** In the new-ID build, before normal settings
   load: (a) read the old domain with `UserDefaults(suiteName: "<old bundle id>")` and copy known
   keys into `.standard`, guarded by a one-time flag in the *new* domain; (b) for Keychain, read the
   old service/account, write to the new service, then delete the old item — if the ACL blocks the
   read, fall back to an explicit "re-enter your Youdao credentials" prompt instead of failing
   silently; (c) if the old domain had auto-launch enabled, call `SMAppService.mainApp.register()`;
   (d) show a one-time note that macOS needs permissions re-granted.
2. **Side-by-side beta.** Publish a new-ID build with a distinct display name/path for one cycle
   (for example "Seek (Beta)") while the old-ID stable build remains. Verify preferences, Keychain,
   login item, URL handling, and TCC re-prompts on a clean user account. Do not install both IDs as
   the handler for `translatz://` at the same time.
3. **Switch all four IDs in one release train.** Update `bundleIdPrefix` and every explicit
   `PRODUCT_BUNDLE_IDENTIFIER`/`CFBundleURLName` in the four `project.yml` files and regenerate
   projects. Keep the old-ID build available for rollback for one or two releases.
4. **Cleanup.** Remove migration shims and old-ID constants after the rollback window; the old app's
   final build unregisters its own `SMAppService` login item and is documented as "uninstall after
   the new app has imported settings". Never reuse an old bundle ID for a different app.
5. **TCC expectation.** Accessibility/Input Monitoring/Screen Recording/Automation grants cannot be
   copied programmatically (`TCC.db` is protected). Users must re-grant once; the onboarding copy
   must say so, and `AEDeterminePermissionToAutomateTarget` will re-prompt naturally.

## Consequences

- All apps share one deployment floor and one privacy posture; App Store/privacy answers are now
  derivable from the four manifests instead of one.
- Removing TapMouse's empty entitlements file removes a misleading artifact; Monitor-Z's Apple Events
  path is now correctly entitled for the hardened runtime.
- Bundle IDs remain split in the short term (`com.elegracer`, `com.tapmouse`, `com.best`). This is
  deliberate debt, tracked by the migration plan above, not an oversight.
- The rename is a user-visible migration, not a find-and-replace: it needs a release train, old-ID
  fallback, and re-grant instructions. Budget for it explicitly.

## Revisit when

- The org owns a stable reverse-DNS prefix and is ready to run the migration above → execute phases
  0–5 and update this ADR's status to Superseded with the new IDs recorded.
- Any app adopts App Sandbox or an App Group → redo the entitlements and the UserDefaults/Keychain
  migration *before* enabling the sandbox, because the old domain may no longer be readable.
- Apple adds required-reason API categories used by AppzKit or a new dependency → update the
  evidence table and manifests; do not copy reason codes without a call site.
