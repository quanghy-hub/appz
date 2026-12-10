#if DEBUG
    import CoreGraphics
    import Foundation

    struct UIDebugDragStateMachine {
        let dragThreshold: CGFloat
        let cornerThreshold: CGFloat
        private(set) var dragStart: CGPoint?
        private(set) var didDragRectangle = false
        private(set) var pendingCorner: CGPoint?

        init(dragThreshold: CGFloat = 3, cornerThreshold: CGFloat = 6) {
            self.dragThreshold = dragThreshold
            self.cornerThreshold = cornerThreshold
        }

        enum DragAction: Equatable {
            case none
            case updateDrag(start: CGPoint, current: CGPoint)
            case setRectangle(start: CGPoint, end: CGPoint)
            case setPendingCorner(CGPoint?)
        }

        mutating func startDrag(at point: CGPoint) {
            dragStart = point
            didDragRectangle = false
        }

        mutating func updateDrag(to current: CGPoint) -> DragAction {
            guard let dragStart else { return .none }
            if !didDragRectangle {
                guard distance(from: dragStart, to: current) >= dragThreshold else { return .none }
                didDragRectangle = true
            }
            pendingCorner = nil
            return .updateDrag(start: dragStart, current: current)
        }

        mutating func finishDrag(at point: CGPoint) -> DragAction {
            guard let dragStart else {
                // Requirement 4(a): finishDrag must do nothing when dragStart is nil
                return .none
            }

            let action: DragAction = if didDragRectangle {
                .setRectangle(start: dragStart, end: point)
            } else {
                handleCornerClick(at: point)
            }

            self.dragStart = nil
            didDragRectangle = false
            return action
        }

        mutating func handleCornerClick(at point: CGPoint) -> DragAction {
            if let pendingCorner {
                let action: DragAction = if distance(from: pendingCorner, to: point) >= cornerThreshold {
                    .setRectangle(start: pendingCorner, end: point)
                } else {
                    .none
                }
                self.pendingCorner = nil
                return action
            } else {
                pendingCorner = point
                return .setPendingCorner(point)
            }
        }

        mutating func resetPendingCorner() {
            pendingCorner = nil
        }

        private func distance(from first: CGPoint, to second: CGPoint) -> CGFloat {
            hypot(first.x - second.x, first.y - second.y)
        }
    }
#endif
