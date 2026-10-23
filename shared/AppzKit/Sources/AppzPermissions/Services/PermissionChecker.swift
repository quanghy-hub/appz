import ApplicationServices
import CoreGraphics
import Foundation
#if canImport(IOKit)
    import IOKit
#endif

public protocol PermissionChecking: Sendable {
    func isGranted(for type: MacPermissionType) -> Bool
    func request(for type: MacPermissionType)
}

public struct SystemPermissionChecker: PermissionChecking {
    public init() {}

    public func isGranted(for type: MacPermissionType) -> Bool {
        switch type {
        case .accessibility:
            return AXIsProcessTrusted()
        case .screenCapture:
            return CGPreflightScreenCaptureAccess()
        case .inputMonitoring:
            #if canImport(IOKit)
                if #available(macOS 10.15, *) {
                    let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
                    return access == kIOHIDAccessTypeGranted
                }
            #endif
            return AXIsProcessTrusted()
        case let .automation(bundleIdentifier):
            let targetBundleID = bundleIdentifier ?? "com.apple.systemevents"
            var desc = AEAddressDesc()
            let data = Array(targetBundleID.utf8)
            _ = data.withUnsafeBufferPointer { buffer in
                AECreateDesc(typeApplicationBundleID, buffer.baseAddress, buffer.count, &desc)
            }
            let status = AEDeterminePermissionToAutomateTarget(&desc, typeWildCard, typeWildCard, false)
            AEDisposeDesc(&desc)
            if status == noErr {
                return true
            } else if status == errAEEventNotPermitted || status == -1744 /* errAEEventWouldRequireUserConsent */ {
                return false
            } else {
                // If target app is not running (-600 / procNotFound) or unprompted,
                // do not block or treat as denied, and never execute live AppleScript in polling loops.
                return status != -1743
            }
        }
    }

    public func request(for type: MacPermissionType) {
        switch type {
        case .accessibility:
            let key = "AXTrustedCheckOptionPrompt" as CFString
            let options = [key: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        case .screenCapture:
            if !CGPreflightScreenCaptureAccess() {
                _ = CGRequestScreenCaptureAccess()
            }
        case .inputMonitoring:
            #if canImport(IOKit)
                if #available(macOS 10.15, *) {
                    _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
                }
            #endif
        case let .automation(bundleIdentifier):
            let targetBundleID = bundleIdentifier ?? "com.apple.systemevents"
            var desc = AEAddressDesc()
            let data = Array(targetBundleID.utf8)
            _ = data.withUnsafeBufferPointer { buffer in
                AECreateDesc(typeApplicationBundleID, buffer.baseAddress, buffer.count, &desc)
            }
            _ = AEDeterminePermissionToAutomateTarget(&desc, typeWildCard, typeWildCard, true)
            AEDisposeDesc(&desc)
        }
    }
}
