import AppKit
import AppzPermissions
import Foundation

/// Centralized manager for macOS system permissions required by TextZ.
/// Uses the shared AppzPermissions engine under the hood.
@MainActor
public final class PermissionManager: ObservableObject {
    public static let shared = PermissionManager()

    public let coordinator: PermissionCoordinator

    public static let screenCaptureItem = PermissionItem(
        id: "screenCapture",
        type: .screenCapture,
        title: L10n.string("permission.screen_capture.title"),
        description: L10n.string("permission.screen_capture.description"),
        iconSystemName: "rectangle.dashed.badge.record",
        isRequired: true
    )

    public static let accessibilityItem = PermissionItem(
        id: "accessibility",
        type: .accessibility,
        title: L10n.string("permission.accessibility.title"),
        description: L10n.string("permission.accessibility.description"),
        iconSystemName: "hand.raised.fill",
        isRequired: true
    )

    public static let microphoneItem = PermissionItem(
        id: "microphone",
        type: .microphone,
        title: L10n.string("permission.microphone.title"),
        description: L10n.string("permission.microphone.description"),
        iconSystemName: "mic.fill",
        isRequired: true
    )

    public static let speechRecognitionItem = PermissionItem(
        id: "speechRecognition",
        type: .speechRecognition,
        title: L10n.string("permission.speech_recognition.title"),
        description: L10n.string("permission.speech_recognition.description"),
        iconSystemName: "waveform",
        isRequired: false
    )

    public var hasScreenCapture: Bool {
        coordinator.isGranted(for: Self.screenCaptureItem)
    }

    public var hasAccessibility: Bool {
        coordinator.isGranted(for: Self.accessibilityItem)
    }

    public var anyMissing: Bool {
        coordinator.anyMissing
    }

    public convenience init() {
        self.init(checker: SystemPermissionChecker())
    }

    public init(checker: any PermissionChecking) {
        let appIdentity = AppIdentity(
            name: "TextZ",
            subtitle: L10n.string("permission.subtitle"),
            iconSystemName: "character.book.closed.fill",
            gradientColors: [.blue, .indigo]
        )
        coordinator = PermissionCoordinator(
            appIdentity: appIdentity,
            items: [Self.accessibilityItem, Self.screenCaptureItem, Self.microphoneItem, Self.speechRecognitionItem],
            checker: checker
        )
    }

    public func checkPermissions() {
        coordinator.checkPermissions(notifyIfChanged: true)
    }
}
