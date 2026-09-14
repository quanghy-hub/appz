import AppKit
import Foundation
import ServiceManagement
import os

public enum LaunchAtLoginError: LocalizedError, Sendable {
    case registrationFailed(String)
    case unregistrationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .registrationFailed(let message):
            return "Failed to enable launch at login: \(message)"
        case .unregistrationFailed(let message):
            return "Failed to disable launch at login: \(message)"
        }
    }
}

@MainActor
public final class LaunchAtLoginManager: ObservableObject {
    public static let shared = LaunchAtLoginManager()
    private nonisolated static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.appz.kit", category: "LaunchAtLogin")

    private init() {}

    public var isEnabled: Bool {
        Self.isAppServiceEnabled
    }

    public var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    public nonisolated static var isAppServiceEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    public nonisolated static func setAppServiceEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status == .notFound || service.status == .notRegistered || service.status != .enabled {
                    try service.register()
                    logger.info("Registered mainApp for launch at login")
                }
            } else {
                if service.status == .enabled {
                    try service.unregister()
                    logger.info("Unregistered mainApp from launch at login")
                }
            }
        } catch {
            logger.warning("LaunchAtLoginManager update failed: \(error.localizedDescription)")
            if enabled {
                throw LaunchAtLoginError.registrationFailed(error.localizedDescription)
            } else {
                throw LaunchAtLoginError.unregistrationFailed(error.localizedDescription)
            }
        }
    }

    public func setEnabled(_ enabled: Bool) throws {
        try Self.setAppServiceEnabled(enabled)
    }

    public var isEnabledSetter: Bool {
        get { isEnabled }
        set { try? setEnabled(newValue) }
    }

    public func openSystemLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
