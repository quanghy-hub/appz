import Combine
import Foundation

// Typed notifier replacing stringly-typed userInfo ["text": String] in TranslationPanelNotifications.
// Mirrors gesture's sendRuntimeMessage typed payload.

public struct TranslationRequest: Sendable, Equatable {
    public let id = UUID()
    public let text: String
    public init(text: String) {
        self.text = text
    }
}

@MainActor
final class TranslationPanelNotifier: ObservableObject {
    static let shared = TranslationPanelNotifier()

    let triggerSubject = PassthroughSubject<TranslationRequest, Never>()
    let requestSubject = PassthroughSubject<TranslationRequest, Never>()
    let hoverSubject = PassthroughSubject<Bool, Never>()

    func trigger(_ text: String) {
        let req = TranslationRequest(text: text)
        triggerSubject.send(req)
        // Also post legacy notification for backward compat
        NotificationCenter.default.post(name: .triggerTranslationNotification, object: nil, userInfo: ["text": text])
    }

    func request(_ text: String) {
        let req = TranslationRequest(text: text)
        requestSubject.send(req)
        NotificationCenter.default.post(name: .requestTranslationNotification, object: nil, userInfo: ["text": text])
    }

    func hoverChanged(_ isHovering: Bool) {
        hoverSubject.send(isHovering)
        NotificationCenter.default.post(name: .translationPanelHoverChanged, object: nil, userInfo: ["isHovering": isHovering])
    }
}
