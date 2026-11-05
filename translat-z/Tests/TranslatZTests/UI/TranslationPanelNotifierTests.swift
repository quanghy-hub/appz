import Combine
import Foundation
@testable import TranslatZ
import XCTest

@MainActor
final class TranslationPanelNotifierTests: XCTestCase {
    private var cancellables: Set<AnyCancellable> = []

    override func tearDown() {
        cancellables.removeAll()
        super.tearDown()
    }

    func testTriggerOnlyEmitsThroughCombineAndNotLegacyNotification() {
        let notifier = TranslationPanelNotifier.shared
        let expectedText = "Hello World \(UUID().uuidString)"

        var combineReceived: [String] = []
        notifier.triggerSubject
            .sink { req in
                combineReceived.append(req.text)
            }
            .store(in: &cancellables)

        var notificationCount = 0
        let token = NotificationCenter.default.addObserver(
            forName: Notification.Name("triggerTranslationNotification"),
            object: nil,
            queue: .main
        ) { _ in
            notificationCount += 1
        }
        defer {
            NotificationCenter.default.removeObserver(token)
        }

        notifier.trigger(expectedText)

        XCTAssertEqual(combineReceived, [expectedText], "Trigger should emit the typed TranslationRequest via Combine")
        XCTAssertEqual(notificationCount, 0, "Legacy triggerTranslationNotification must not be posted to prevent duplicate translations")
    }

    func testRequestSubjectEmitsTypedPayload() {
        let notifier = TranslationPanelNotifier.shared
        let expectedText = "Request text \(UUID().uuidString)"

        var received: [String] = []
        notifier.requestSubject
            .sink { req in
                received.append(req.text)
            }
            .store(in: &cancellables)

        notifier.request(expectedText)
        XCTAssertEqual(received, [expectedText])
    }

    func testHoverSubjectEmitsState() {
        let notifier = TranslationPanelNotifier.shared
        var received: [Bool] = []
        notifier.hoverSubject
            .sink { isHovering in
                received.append(isHovering)
            }
            .store(in: &cancellables)

        notifier.hoverChanged(true)
        notifier.hoverChanged(false)
        XCTAssertEqual(received, [true, false])
    }
}
