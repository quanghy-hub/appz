import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - Permission checkers

/// Preflight and request seam for the permission matrix. Implementations must keep `preflight` free of OS prompts
/// and perform at most one prompt in `request`.
protocol MonitorPermissionChecking: Sendable {
    /// Reads the current state without prompting.
    func preflight(_ permission: MonitorPermission) -> MonitorPermissionStatus
    /// Performs at most one OS prompt (never called from preflight / launch code).
    func request(_ permission: MonitorPermission) -> MonitorPermissionStatus
    /// Per-browser Apple Events states, keyed by bundle identifier. Automation permission is
    /// granted per target app, so one denied browser must not disable the other.
    func browserAutomationStatuses() -> [String: MonitorPermissionStatus]
}

extension MonitorPermissionChecking {
    /// Default: every browser shares the aggregate Apple Events state (test doubles).
    func browserAutomationStatuses() -> [String: MonitorPermissionStatus] {
        let aggregate = preflight(.appleEvents)
        return Dictionary(uniqueKeysWithValues: BrowserTarget.allCases.map { ($0.bundleIdentifier, aggregate) })
    }
}

/// Live implementation backed by the OS privacy APIs.
struct SystemMonitorPermissionChecker: MonitorPermissionChecking {
    /// Browsers whose tabs Monitor-Z can control. Apple Events permission is granted per target app.
    static let browserBundleIdentifiers = BrowserTarget.allCases.map(\.bundleIdentifier)

    func preflight(_ permission: MonitorPermission) -> MonitorPermissionStatus {
        switch permission {
        case .accessibility:
            AXIsProcessTrusted() ? .granted : .denied
        case .appleEvents:
            Self.aggregate(Self.browserBundleIdentifiers.map(Self.preflightAutomation))
        case .audioCapture:
            // There is no public API to preflight the System Audio Recording TCC service. The prompt is shown
            // by macOS when the first aggregate device containing a Core Audio tap starts; until then the honest
            // state is "not requested". Never probe Screen Recording instead: it is a different permission and
            // its prompt would confuse the user.
            .notDetermined
        }
    }

    func browserAutomationStatuses() -> [String: MonitorPermissionStatus] {
        Dictionary(uniqueKeysWithValues: Self.browserBundleIdentifiers.map {
            ($0, Self.preflightAutomation($0))
        })
    }

    func request(_ permission: MonitorPermission) -> MonitorPermissionStatus {
        switch permission {
        case .accessibility:
            let options = ["AXTrustedCheckOptionPrompt" as CFString: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            return AXIsProcessTrusted() ? .granted : .denied
        case .appleEvents:
            return Self.requestAppleEvents()
        case .audioCapture:
            // No public request API. Returning `.notDetermined` keeps the UI truthful; the actual prompt is
            // triggered by Core Audio on the first capture, and `NSAudioCaptureUsageDescription` supplies its text.
            return .notDetermined
        }
    }

    /// Combines per-target Apple Events states. One denied target wins, then one pending target, and a granted
    /// target combined with an unavailable target (browser not installed) is still considered granted.
    static func aggregate(_ statuses: [MonitorPermissionStatus]) -> MonitorPermissionStatus {
        if statuses.isEmpty {
            return .unknown
        }
        if statuses.contains(.denied) {
            return .denied
        }
        if statuses.contains(.notDetermined) {
            return .notDetermined
        }
        if statuses.contains(.granted) {
            return .granted
        }
        return .unknown
    }

    static func preflightAutomation(_ bundleIdentifier: String) -> MonitorPermissionStatus {
        var address = AEAddressDesc()
        let bytes = Array(bundleIdentifier.utf8)
        let created = bytes.withUnsafeBufferPointer { buffer in
            AECreateDesc(typeApplicationBundleID, buffer.baseAddress, buffer.count, &address)
        }
        guard created == noErr else { return .unknown }
        defer { AEDisposeDesc(&address) }

        let status = AEDeterminePermissionToAutomateTarget(&address, typeWildCard, typeWildCard, false)
        if status == noErr {
            return .granted
        }
        if status == errAEEventNotPermitted {
            return .denied
        }
        if status == OSStatus(-1744) { // errAEEventWouldRequireUserConsent
            return .notDetermined
        }
        // -600 (procNotFound) and any other value mean the target cannot be resolved; do not claim it is denied.
        return .unknown
    }

    @discardableResult
    static func requestAutomation(_ bundleIdentifier: String) -> OSStatus {
        var address = AEAddressDesc()
        let bytes = Array(bundleIdentifier.utf8)
        let created = bytes.withUnsafeBufferPointer { buffer in
            AECreateDesc(typeApplicationBundleID, buffer.baseAddress, buffer.count, &address)
        }
        guard created == noErr else { return OSStatus(created) }
        defer { AEDisposeDesc(&address) }
        return AEDeterminePermissionToAutomateTarget(&address, typeWildCard, typeWildCard, true)
    }

    /// Prompts for the first target that can still show a prompt. At most one OS prompt per call.
    static func requestAppleEvents() -> MonitorPermissionStatus {
        let states = Dictionary(uniqueKeysWithValues: browserBundleIdentifiers.map {
            ($0, preflightAutomation($0))
        })

        // A denial is per target app: it blocks re-prompting that browser only, never the prompt
        // for another browser that is still notDetermined/unknown.
        let target = browserBundleIdentifiers.first { states[$0] == .notDetermined }
            ?? browserBundleIdentifiers.first { states[$0] == .unknown }
        if let target {
            requestAutomation(target)
        }
        return aggregate(browserBundleIdentifiers.map(preflightAutomation))
    }
}
