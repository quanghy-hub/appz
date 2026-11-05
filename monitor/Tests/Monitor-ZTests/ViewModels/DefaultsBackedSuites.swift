import Testing

/// J2f: Parent suite with `.serialized` to prevent concurrent UserDefaults.standard access
/// across MenuBarIconViewModelTests, SettingsViewModelTests, and MusicBlockerViewModelTests.
/// Swift Testing runs child suites serially when the parent is serialized.
@Suite(.serialized)
enum DefaultsBackedSuites {}
