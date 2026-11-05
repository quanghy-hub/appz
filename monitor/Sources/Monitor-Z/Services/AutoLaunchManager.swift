import AppzFoundation
import Foundation
import os.log

/// Injectable protocol for launch-at-login management.
protocol AutoLaunchManaging {
    /// Whether the login item is currently registered.
    var isEnabled: Bool { get }
    /// Enable or disable the login item. Throws on failure.
    func setEnabled(_ enabled: Bool) throws
}

/// Manages login item registration via SMAppService using AppzFoundation.LaunchAtLoginManager.
final class AutoLaunchManager: AutoLaunchManaging {
    typealias AutoLaunchError = LaunchAtLoginError

    init() {}

    var isEnabled: Bool {
        LaunchAtLoginManager.isAppServiceEnabled
    }

    /// Attempts to set the enabled state, throwing on failure so callers can surface UI feedback.
    func setEnabled(_ enabled: Bool) throws {
        try LaunchAtLoginManager.setAppServiceEnabled(enabled)
    }

    /// Legacy setter for @AppStorage didSet; logs but does not throw (UI binding compatibility)
    var isEnabledSetter: Bool {
        get { isEnabled }
        set { try? setEnabled(newValue) }
    }
}
