import MonitorCore

// The traffic/stats value models and formatters live in the MonitorCore library target;
// these aliases let the app target refer to them by their short names.
typealias AudioMixerItem = MonitorCore.AudioMixerItem
typealias AudioMixerTargetKind = MonitorCore.AudioMixerTargetKind
typealias BrowserTarget = MonitorCore.BrowserTarget
typealias VolumeMath = MonitorCore.VolumeMath
typealias BatteryInfo = MonitorCore.BatteryInfo
typealias BrowserAudioTab = MonitorCore.BrowserAudioTab
typealias NetSpeedUpdateInterval = MonitorCore.NetSpeedUpdateInterval
typealias NetTrafficStat = MonitorCore.NetTrafficStat
typealias PollingSettings = MonitorCore.PollingSettings
typealias SpeedFormatter = MonitorCore.SpeedFormatter
typealias SpeedUnit = MonitorCore.SpeedUnit
