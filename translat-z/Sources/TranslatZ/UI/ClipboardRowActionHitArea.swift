import SwiftUI

extension View {
    func clipboardRowActionHitArea() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
    }
}
