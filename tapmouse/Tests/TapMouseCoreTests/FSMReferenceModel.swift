import Foundation
@testable import TapMouseCore

// MARK: - Reference model

/// Model nhỏ phản chiếu hợp đồng của `MappingEngine` (không copy code của engine: chỉ luật trong
/// STATE_MACHINE.md + chú thích của `HoldComboSettings`/`MappingEngine`).
struct ReferenceModel {
    struct Config {
        let primary: MouseButton
        let staleTimeout: TimeInterval
        let scrollThreshold: Int
        let scrollRepeatInterval: TimeInterval
        let blockOriginal: Bool
        let mappedSecondaries: Set<MouseButton>
        let mappedScrolls: Set<ScrollDirection>
        let action: UserAction
    }

    let config: Config
    private(set) var primaryActive = false
    private(set) var heldSecondaries: Set<MouseButton> = []
    private var consumedAt: [MouseButton: TimeInterval] = [:]
    private var lastPrimaryEvent: TimeInterval = 0
    private var scrollSteps: [ScrollDirection: Int] = [:]
    private var lastScrollExec: [ScrollDirection: TimeInterval] = [:]
    /// Action engine ghi vào ring buffer (kể cả action mà app chặn vì gesture khác chiếm).
    var engineExecutions = 0
    /// Action thực sự chạy ở phía app (sau khi trừ combo bị gesture khác chặn).
    var deliveredExecutions = 0

    mutating func reset() {
        primaryActive = false
        heldSecondaries.removeAll()
        consumedAt.removeAll()
        scrollSteps.removeAll()
        lastScrollExec.removeAll()
        engineExecutions = 0
        deliveredExecutions = 0
    }

    mutating func buttonDown(_ button: MouseButton, now: TimeInterval) -> MappingDecision {
        expire(now: now)
        if primaryActive {
            lastPrimaryEvent = now
        }
        if button == config.primary {
            primaryActive = true
            lastPrimaryEvent = now
            return .passThrough
        }
        guard primaryActive else {
            // Không có primary: layer riêng của nút phụ đều tắt → passThrough.
            return .passThrough
        }
        if consumedAt[button] != nil {
            // DOWN lặp khi nút phụ còn giữ: consume, không fire lần hai (no double fire).
            consumedAt[button] = now
            return .consumeButtonAction(blockOriginalInput: config.blockOriginal)
        }
        guard config.mappedSecondaries.contains(button) else {
            return .passThrough
        }
        heldSecondaries.insert(button)
        consumedAt[button] = now
        engineExecutions += 1
        return .executeAction(config.action, blockOriginalInput: config.blockOriginal)
    }

    mutating func buttonUp(_ button: MouseButton, now: TimeInterval) -> MappingDecision {
        expire(now: now)
        if primaryActive {
            lastPrimaryEvent = now
        }
        if consumedAt.removeValue(forKey: button) != nil {
            heldSecondaries.remove(button)
            return .consumeButtonAction(blockOriginalInput: config.blockOriginal)
        }
        if button == config.primary, primaryActive {
            primaryActive = false
            scrollSteps.removeAll()
            lastScrollExec.removeAll()
        }
        return .passThrough
    }

    mutating func scroll(_ direction: ScrollDirection, now: TimeInterval) -> MappingDecision {
        expire(now: now)
        if primaryActive {
            lastPrimaryEvent = now
        }
        guard primaryActive, config.mappedScrolls.contains(direction) else {
            return .passThrough
        }
        let steps = (scrollSteps[direction] ?? 0) + 1
        scrollSteps[direction] = steps
        let last = lastScrollExec[direction] ?? -.infinity
        if steps >= config.scrollThreshold, now - last >= config.scrollRepeatInterval {
            scrollSteps[direction] = 0
            lastScrollExec[direction] = now
            engineExecutions += 1
            return .executeAction(config.action, blockOriginalInput: config.blockOriginal)
        }
        return .consumeButtonAction(blockOriginalInput: config.blockOriginal)
    }

    /// UP bị mất: primary expire khi không có event nào trong `staleTimeout`; nút phụ đã chiếm cũng
    /// được giải phóng theo (engine làm y hệt).
    mutating func expire(now: TimeInterval) {
        if primaryActive, now - lastPrimaryEvent > config.staleTimeout {
            primaryActive = false
            heldSecondaries.removeAll()
            consumedAt.removeAll()
            scrollSteps.removeAll()
            lastScrollExec.removeAll()
        }
        for (button, since) in consumedAt where now - since > config.staleTimeout {
            consumedAt.removeValue(forKey: button)
            heldSecondaries.remove(button)
        }
    }
}
