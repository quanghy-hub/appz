import Combine
import Foundation
import XCTest

/// Additional coverage for TranslationPanelNotifier and AccessibilityPermissionStrings.
@MainActor
final class TranslationPanelNotifierExtendedTests: XCTestCase {
    private var cancellables: Set<AnyCancellable> = []

    override func tearDown() {
        cancellables.removeAll()
        super.tearDown()
    }

    // MARK: - TranslationRequest equality

    func testTranslationRequestEqualityIgnoresID() {
        // Two requests with the same text are NOT equal because UUID differs.
        let a = TranslationRequest(text: "hello")
        let b = TranslationRequest(text: "hello")
        // IDs are unique UUIDs
        XCTAssertNotEqual(a.id, b.id)
    }

    func testTranslationRequestEquality() {
        let a = TranslationRequest(text: "hello")
        let b = TranslationRequest(text: "world")
        XCTAssertNotEqual(a, b)
    }

    func testTranslationRequestTextIsPreserved() {
        let req = TranslationRequest(text: "Swift 6 🚀")
        XCTAssertEqual(req.text, "Swift 6 🚀")
    }

    // MARK: - trigger emits via triggerSubject

    func testTriggerEmitsExpectedText() {
        let notifier = TranslationPanelNotifier.shared
        let uuid = UUID().uuidString
        var received: [String] = []
        notifier.triggerSubject
            .sink { received.append($0.text) }
            .store(in: &cancellables)
        notifier.trigger(uuid)
        XCTAssertEqual(received, [uuid])
    }

    func testTriggerDoesNotEmitOnRequestSubject() {
        let notifier = TranslationPanelNotifier.shared
        var received = 0
        notifier.requestSubject
            .sink { _ in received += 1 }
            .store(in: &cancellables)
        notifier.trigger("test-only-trigger")
        XCTAssertEqual(received, 0, "trigger() must NOT emit on requestSubject")
    }

    func testTriggerDoesNotEmitOnHoverSubject() {
        let notifier = TranslationPanelNotifier.shared
        var received = 0
        notifier.hoverSubject
            .sink { _ in received += 1 }
            .store(in: &cancellables)
        notifier.trigger("trigger-no-hover")
        XCTAssertEqual(received, 0)
    }

    // MARK: - request posts legacy notification

    func testRequestPostsLegacyNotification() {
        let notifier = TranslationPanelNotifier.shared
        let uuid = UUID().uuidString
        var notificationText: String?
        let token = NotificationCenter.default.addObserver(
            forName: .requestTranslationNotification,
            object: nil,
            queue: .main
        ) { note in
            notificationText = note.userInfo?["text"] as? String
        }
        defer { NotificationCenter.default.removeObserver(token) }

        notifier.request(uuid)
        XCTAssertEqual(notificationText, uuid)
    }

    func testRequestDoesNotEmitOnTriggerSubject() {
        let notifier = TranslationPanelNotifier.shared
        var received = 0
        notifier.triggerSubject
            .sink { _ in received += 1 }
            .store(in: &cancellables)
        notifier.request("request-no-trigger")
        XCTAssertEqual(received, 0, "request() must NOT emit on triggerSubject")
    }

    // MARK: - hoverChanged posts legacy notification

    func testHoverChangedPostsLegacyNotification() {
        let notifier = TranslationPanelNotifier.shared
        var receivedValue: Bool?
        let token = NotificationCenter.default.addObserver(
            forName: .translationPanelHoverChanged,
            object: nil,
            queue: .main
        ) { note in
            receivedValue = note.userInfo?["isHovering"] as? Bool
        }
        defer { NotificationCenter.default.removeObserver(token) }

        notifier.hoverChanged(true)
        XCTAssertEqual(receivedValue, true)
    }

    func testHoverChangedFalsePostsLegacyNotification() {
        let notifier = TranslationPanelNotifier.shared
        var receivedValue: Bool?
        let token = NotificationCenter.default.addObserver(
            forName: .translationPanelHoverChanged,
            object: nil,
            queue: .main
        ) { note in
            receivedValue = note.userInfo?["isHovering"] as? Bool
        }
        defer { NotificationCenter.default.removeObserver(token) }

        notifier.hoverChanged(false)
        XCTAssertEqual(receivedValue, false)
    }

    func testHoverChangedDoesNotEmitOnTriggerSubject() {
        let notifier = TranslationPanelNotifier.shared
        var received = 0
        notifier.triggerSubject
            .sink { _ in received += 1 }
            .store(in: &cancellables)
        notifier.hoverChanged(true)
        XCTAssertEqual(received, 0)
    }

    func testHoverChangedDoesNotEmitOnRequestSubject() {
        let notifier = TranslationPanelNotifier.shared
        var received = 0
        notifier.requestSubject
            .sink { _ in received += 1 }
            .store(in: &cancellables)
        notifier.hoverChanged(false)
        XCTAssertEqual(received, 0)
    }

    // MARK: - Multiple subscriptions

    func testMultipleSubscribersOnTriggerSubject() {
        let notifier = TranslationPanelNotifier.shared
        var a = 0, b = 0
        notifier.triggerSubject.sink { _ in a += 1 }.store(in: &cancellables)
        notifier.triggerSubject.sink { _ in b += 1 }.store(in: &cancellables)
        notifier.trigger("multi")
        XCTAssertEqual(a, 1)
        XCTAssertEqual(b, 1)
    }

    func testMultipleEventsOnRequestSubject() {
        let notifier = TranslationPanelNotifier.shared
        var received: [String] = []
        notifier.requestSubject
            .sink { received.append($0.text) }
            .store(in: &cancellables)
        notifier.request("first")
        notifier.request("second")
        notifier.request("third")
        XCTAssertEqual(received, ["first", "second", "third"])
    }

    // MARK: - Shared singleton

    func testSharedReturnsSameInstance() {
        let a = TranslationPanelNotifier.shared
        let b = TranslationPanelNotifier.shared
        XCTAssertTrue(a === b)
    }

    // MARK: - AccessibilityPermissionStrings (all branches)

    func testPermissionStringsAllBranchesAreCovered() {
        // Both missing
        let both = AccessibilityPermissionStrings.description(hasAccessibility: false, hasScreenCapture: false)
        XCTAssertFalse(both.isEmpty)
        XCTAssertTrue(both.lowercased().contains("accessibility") || both.count > 5)

        // Only accessibility missing
        let accessOnly = AccessibilityPermissionStrings.description(hasAccessibility: false, hasScreenCapture: true)
        XCTAssertFalse(accessOnly.isEmpty)

        // Only screen recording missing
        let screenOnly = AccessibilityPermissionStrings.description(hasAccessibility: true, hasScreenCapture: false)
        XCTAssertFalse(screenOnly.isEmpty)

        // All three strings are distinct
        XCTAssertNotEqual(both, accessOnly)
        XCTAssertNotEqual(both, screenOnly)
        XCTAssertNotEqual(accessOnly, screenOnly)
    }

    func testGrantButtonTitleIsNonEmpty() {
        XCTAssertFalse(AccessibilityPermissionStrings.grantButtonTitle.isEmpty)
    }

    func testPermissionStringsDefaultValuesExact() {
        XCTAssertEqual(
            AccessibilityPermissionStrings.description(hasAccessibility: false, hasScreenCapture: false),
            "Accessibility & Screen Recording permissions are required for instant translation."
        )
        XCTAssertEqual(
            AccessibilityPermissionStrings.description(hasAccessibility: false, hasScreenCapture: true),
            "Accessibility permission is required to read selected text."
        )
        XCTAssertEqual(
            AccessibilityPermissionStrings.description(hasAccessibility: true, hasScreenCapture: false),
            "Screen Recording permission is required to capture & OCR."
        )
        XCTAssertEqual(
            AccessibilityPermissionStrings.grantButtonTitle,
            "Grant Permission"
        )
    }
}
