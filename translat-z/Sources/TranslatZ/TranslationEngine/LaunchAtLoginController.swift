import AppzFoundation
import Foundation

enum LaunchAtLoginController {
    static var isEnabled: Bool {
        LaunchAtLoginManager.isAppServiceEnabled
    }

    static func setEnabled(_ enabled: Bool) throws {
        try LaunchAtLoginManager.setAppServiceEnabled(enabled)
    }
}
