import AppzFoundation
import Foundation
import os.log

/// Manages login item registration via SMAppService using AppzFoundation.LaunchAtLoginManager.
final class AutoLaunchManager {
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
