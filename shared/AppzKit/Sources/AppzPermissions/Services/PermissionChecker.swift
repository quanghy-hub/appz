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
        case .automation:
            let testScript = "tell application \"System Events\" to return name"
            var errorInfo: NSDictionary?
            if let script = NSAppleScript(source: testScript) {
                let eventResult = script.executeAndReturnError(&errorInfo)
                if errorInfo == nil && eventResult.stringValue != nil {
                    return true
                }
                if let errorNumber = errorInfo?[NSAppleScript.errorNumber] as? Int {
                    if errorNumber == -1743 { // errAEEventNotPermitted
                        return false
                    }
                }
            }
            return true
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
        case .automation:
            break
        }
    }
}
