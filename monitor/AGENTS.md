# Monitor-Z

macOS menu bar utility for network traffic, system monitoring, and per-process audio mixer.

## Entry Points
- `Sources/Monitor-Z/MonitorZApp.swift`: SwiftUI App entry point and status bar item lifecycle.
- `Sources/Monitor-Z/Views/MenuContentView.swift`: Main dropdown menu, permission alerts, and volume mixer.
- `Sources/Monitor-Z/Services/PermissionManager.swift`: System permissions (Accessibility, Automation) & deep links.
- `Sources/Monitor-Z/Services/SystemStatsMonitor.swift`: CPU, RAM, Network, Battery metrics engine.

## Directory Roles
- `Sources/Monitor-Z/Models/`: Data structures (NetTrafficStat, BatteryInfo, AudioMixerItem, SpeedUnit).
- `Sources/Monitor-Z/Services/`: System metrics, audio control (CoreAudio), permissions, script runners.
- `Sources/Monitor-Z/ViewModels/`: Observable models bridging services to SwiftUI views.
- `Sources/Monitor-Z/Views/`: Native macOS menu bar UI, volume sliders, permission sheets.
- `Sources/Monitor-Z/Support/`: Logging (`AppLogger`), permission window controller.
- `Tests/Monitor-ZTests/`: Unit test suite (Swift Testing) for models, formatters, services.

## Essential Commands
- `make build`: Build universal release app bundle (`dist/Monitor-Z.app`).
- `make test`: Run unit tests via test runner.
- `make run`: Launch built app.
- `make format` / `make lint`: Format with SwiftFormat & lint with SwiftLint.
