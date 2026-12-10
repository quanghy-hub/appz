import MonitorCore

// The traffic/stats value models and formatters live in the MonitorCore library target.
// These aliases keep the app (and the app-target-compiled test bundle, whose sources
// cannot import MonitorCore themselves) referring to the same types by their short names.
typealias AudioMixerItem = MonitorCore.AudioMixerItem
typealias AudioMixerTargetKind = MonitorCore.AudioMixerTargetKind
typealias BatteryInfo = MonitorCore.BatteryInfo
typealias BrowserAudioTab = MonitorCore.BrowserAudioTab
typealias NetSpeedUpdateInterval = MonitorCore.NetSpeedUpdateInterval
typealias NetTrafficStat = MonitorCore.NetTrafficStat
typealias PollingSettings = MonitorCore.PollingSettings
typealias SpeedFormatter = MonitorCore.SpeedFormatter
typealias SpeedUnit = MonitorCore.SpeedUnit
