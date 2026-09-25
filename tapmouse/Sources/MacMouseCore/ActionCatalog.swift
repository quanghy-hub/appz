import Foundation

public enum ActionCatalog {
    public static let primaryButtons = MouseButton.allCases.filter(\.canBeHoldComboPrimary)
}
