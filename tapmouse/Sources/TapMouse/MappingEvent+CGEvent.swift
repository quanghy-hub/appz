import ApplicationServices
import Foundation
import TapMouseCore

/// Pha DOWN/dragged/UP và nút của một sự kiện chuột, để chốt I12 qua `PressLedger`.
/// `nil` với cuộn và với nút ngoài `MouseButton`.
struct PressEvent {
    let phase: PressLedger.Phase
    let button: MouseButton

    init?(type: CGEventType, event: CGEvent) {
        switch type {
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp:
            button = .left
        case .rightMouseDown, .rightMouseDragged, .rightMouseUp:
            button = .right
        case .otherMouseDown, .otherMouseDragged, .otherMouseUp:
            guard let other = MouseButton(rawValue: Int(event.getIntegerValueField(.mouseEventButtonNumber))) else {
                return nil
            }
            button = other
        default:
            return nil
        }
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            phase = .down
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            phase = .dragged
        default:
            phase = .up
        }
    }
}

extension MappingEvent {
    init?(cgEventType type: CGEventType, event: CGEvent) {
        switch type {
        case .leftMouseDown:
            self = .buttonDown(.left)
        case .leftMouseUp:
            self = .buttonUp(.left)
        case .rightMouseDown:
            self = .buttonDown(.right)
        case .rightMouseUp:
            self = .buttonUp(.right)
        case .otherMouseDown:
            let buttonNumber = event.getIntegerValueField(.mouseEventButtonNumber)
            guard let button = MouseButton(rawValue: Int(buttonNumber)) else {
                return nil
            }
            self = .buttonDown(button)
        case .otherMouseUp:
            let buttonNumber = event.getIntegerValueField(.mouseEventButtonNumber)
            guard let button = MouseButton(rawValue: Int(buttonNumber)) else {
                return nil
            }
            self = .buttonUp(button)
        case .scrollWheel:
            // Dùng lại extension đã có — tránh nhân bản cascade 19 dòng và giảm số lần
            // đọc ioHIDScrollY (mỗi lần đọc = CGEventCopyIOHIDEvent).
            let delta = event.verticalScrollDirection()
            if delta > 0 {
                self = .scroll(.up)
            } else if delta < 0 {
                self = .scroll(.down)
            } else {
                return nil
            }
        default:
            return nil
        }
    }
}
