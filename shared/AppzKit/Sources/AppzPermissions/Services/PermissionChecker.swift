import ApplicationServices
import AVFoundation
import CoreGraphics
import Foundation
import Speech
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
        case .microphone:
            return AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .speechRecognition:
            return SFSpeechRecognizer.authorizationStatus() == .authorized
        case let .automation(bundleIdentifier):
            let targetBundleID = bundleIdentifier ?? "com.apple.systemevents"
            var desc = AEAddressDesc()
            let data = Array(targetBundleID.utf8)
            _ = data.withUnsafeBufferPointer { buffer in
                AECreateDesc(typeApplicationBundleID, buffer.baseAddress, buffer.count, &desc)
            }
            let status = AEDeterminePermissionToAutomateTarget(&desc, typeWildCard, typeWildCard, false)
            AEDisposeDesc(&desc)
            // Chỉ `noErr` là đã được cấp quyền. Mọi status khác — kể cả các mã lạ như app đích
            // chưa chạy (-600) hay lỗi chưa rõ — đều KHÔNG được coi là granted: mục bắt buộc
            // không được lặng lẽ cho qua trên lỗi lạ (đã biết `errAEEventNotPermitted` / -1744 cũng false).
            return status == noErr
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
        case .microphone:
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        case .speechRecognition:
            SFSpeechRecognizer.requestAuthorization { _ in }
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
