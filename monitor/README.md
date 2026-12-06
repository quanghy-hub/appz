# Monitor-Z

Monitor-Z is a macOS menu bar app for quick network, system, and audio controls.

The menu bar icon shows upload/download speed and optional CPU, RAM, and battery usage bars. The menu also includes update interval settings, start-at-login control, an audio mixer for audible apps/browser tabs, and an optional Apple Music/iTunes blocker with replacement launch support.

Use at your own risk.

# Functions

1. Start at login.
2. Show upload/download speed in the menu bar.
3. Toggle CPU, RAM, and battery indicators with persistent colors.
4. Set update intervals: 1s, 2s, 5s, 10s, 30s.
5. Adjust volume for audible apps and supported Safari/Chrome media tabs.
6. Block Apple Music/iTunes and optionally launch a replacement app or website.
7. Open Activity Monitor when abnormal network traffic needs investigation.

# Note

Per-process network traffic monitoring usually requires `nettop`, which is too CPU-heavy to keep running in the background. This app keeps the menu-bar network display focused on interface-level traffic.

The UI is built with SwiftUI as an `LSUIElement` menu-bar app. It uses CoreAudio process taps for the per-app audio mixer and AppleScript for Safari/Chrome tab volume.

## Permissions

Monitor-Z preflights permissions at launch without prompting. The onboarding card appears only while a required permission is missing, and an OS prompt is sent only when you press **Request Access**. Every card has **Open System Settings** (a direct privacy-pane deep link) and **Re-check**.

| Permission | Needed for | Required? | Where to grant |
| --- | --- | --- | --- |
| Accessibility | Global Media Play key and the Apple Music/iTunes blocker | Yes | Privacy & Security → Accessibility (`Privacy_Accessibility`) |
| Apple Events | Reading playing Safari/Google Chrome tabs and changing each tab's volume | No | Privacy & Security → Automation (`Privacy_Automation`) |
| System Audio Recording (audio capture) | Per-app volume via Core Audio process taps | No | Privacy & Security → Screen & System Audio Recording (`Privacy_ScreenCapture`) |

Info.plist keys actually used:

- `NSAppleEventsUsageDescription` — declared for the Safari/Chrome Apple Events. Without it macOS would terminate the app when the first script runs.
- `NSAudioCaptureUsageDescription` — declared for the Core Audio process taps used by the per-app mixer (macOS 14.2+). Without it the system never prompts and taps deliver silence.
- `NSMicrophoneUsageDescription` is intentionally absent: Monitor-Z never captures microphone input.

If Apple Events is denied, browser-tab volume is disabled with an explanatory state (`PermissionManager.isBrowserAudioAvailable`) instead of failing on every slider tick; app volume, network/system stats, and the music blocker keep working. If System Audio Recording is unavailable, the per-app mixer is marked as limited while the rest of the app keeps running.

The app does not read screen pixels, so it does not request a separate Screen Recording permission. macOS groups System Audio Recording under the Screen & System Audio Recording pane, which is the deep link used above.

## Prerequisites

- **macOS:** 14.4 or later
- **Xcode:** 16.0 or later

## Building the App

Open `Monitor-Z.xcodeproj` in Xcode, select the `Monitor-Z` target, and click Build or Run. Or from the CLI: `make build` compiles the app, `make install` copies it to `/Applications`, and `make run` builds, installs and launches it.

Any PR for feature enhancement or compatibility improvement is welcome.
