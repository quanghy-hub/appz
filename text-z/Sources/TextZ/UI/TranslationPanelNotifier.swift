import Combine
import Foundation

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

    func trigger(_ text: String) {
        let req = TranslationRequest(text: text)
        triggerSubject.send(req)
    }

    func hoverChanged(_ isHovering: Bool) {
        NotificationCenter.default.post(name: .translationPanelHoverChanged, object: nil, userInfo: ["isHovering": isHovering])
    }
}
