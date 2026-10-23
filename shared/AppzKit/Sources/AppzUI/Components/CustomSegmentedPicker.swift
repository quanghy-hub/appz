import SwiftUI

public struct CustomSegmentedPicker<Selection: Hashable>: View {
    /// Một lựa chọn trong picker.
    public struct Item {
        public let tag: Selection
        public let title: String
        public let icon: String?

        public init(tag: Selection, title: String, icon: String? = nil) {
            self.tag = tag
            self.title = title
            self.icon = icon
        }
    }

    @Binding var selection: Selection
    public let items: [Item]

    public init(
        selection: Binding<Selection>,
        items: [Item]
    ) {
        _selection = selection
        self.items = items
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.tag) { item in
                let isSelected = selection == item.tag
                HStack(spacing: 5) {
                    if let icon = item.icon, !icon.isEmpty {
                        Image(systemName: icon)
                            .font(.system(size: 11))
                    }
                    Text(item.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .foregroundColor(isSelected ? .primary : .secondary)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isSelected ? Color.primary.opacity(0.12) : Color.clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6))
                .onTapGesture {
                    withAnimation(.interactiveSpring(response: 0.25, dampingFraction: 0.8, blendDuration: 0)) {
                        selection = item.tag
                    }
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityValue(isSelected ? "Selected" : "")
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(0.06))
        )
    }
}

public extension CustomSegmentedPicker where Selection == Int {
    init(
        selection: Binding<Int>,
        items: [String],
        icons: [String] = []
    ) {
        let mapped = items.indices.map { index in
            Item(tag: index, title: items[index], icon: index < icons.count ? icons[index] : nil)
        }
        self.init(selection: selection, items: mapped)
    }
}
