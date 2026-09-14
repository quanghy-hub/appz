import Foundation

public enum ActionCatalog {
    public static let primaryButtons = MouseButton.allCases.filter(\.canBeHoldComboPrimary)

    public static func activeMappingSummary(for layer: HoldLayer) -> String {
        let activeMappings = layer.activeMappings
        guard !activeMappings.isEmpty else {
            return "0 actions"
        }

        let names = activeMappings.map(\.secondary.displayName)
        let visibleNames = names.prefix(2).joined(separator: ", ")
        let remainingCount = names.count - min(names.count, 2)
        let suffix = remainingCount > 0 ? " +\(remainingCount) more" : ""
        return "\(activeMappings.count) active: \(visibleNames)\(suffix)"
    }
}
