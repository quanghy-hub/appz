import AppKit
import CoreGraphics

public enum ScreenCapturePermission {
    public enum Decision: Equatable, Sendable {
        case proceed
        case promptShownWaitForUser
        case denied
    }

    private static let alreadyRequestedKey = "ScreenCapturePermissionAlreadyRequested"

    public static func decide(
        preflightGranted: Bool,
        alreadyRequestedBefore: Bool,
        requestResult: @autoclosure () -> Bool
    ) -> Decision {
        if preflightGranted {
            return .proceed
        }

        if !alreadyRequestedBefore {
            let granted = requestResult()
            if granted {
                return .proceed
            }
            return .promptShownWaitForUser
        }

        let granted = requestResult()
        if granted {
            return .proceed
        }
        return .denied
    }

    public static func isGranted(preflight: () -> Bool = CGPreflightScreenCaptureAccess) -> Bool {
        preflight()
    }

    public static func checkAccess(
        userDefaults: UserDefaults = .standard,
        preflight: () -> Bool = CGPreflightScreenCaptureAccess,
        request: () -> Bool = CGRequestScreenCaptureAccess
    ) -> Decision {
        let preflightGranted = preflight()
        let alreadyRequested = userDefaults.bool(forKey: alreadyRequestedKey)

        let decision = decide(
            preflightGranted: preflightGranted,
            alreadyRequestedBefore: alreadyRequested,
            requestResult: request()
        )

        if !alreadyRequested {
            userDefaults.set(true, forKey: alreadyRequestedKey)
        }

        return decision
    }

    @discardableResult
    public static func requestAccessIfNeeded(
        userDefaults: UserDefaults = .standard,
        preflight: () -> Bool = CGPreflightScreenCaptureAccess,
        request: () -> Bool = CGRequestScreenCaptureAccess
    ) -> Bool {
        let decision = checkAccess(userDefaults: userDefaults, preflight: preflight, request: request)
        return decision == .proceed
    }
}
