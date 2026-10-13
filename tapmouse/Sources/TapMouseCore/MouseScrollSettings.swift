import Foundation

public enum MouseScrollActionMode: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case macOSAccelerated
    case lineSteps
    case pixelSteps

    public var id: String {
        rawValue
    }

    public var displayName: String {
        switch self {
        case .macOSAccelerated:
            "macOS"
        case .lineSteps:
            "Lines"
        case .pixelSteps:
            "Pixels"
        }
    }
}

public struct MouseScrollSettings: Codable, Hashable, Sendable {
    public var invertWheelDirection: Bool
    public var verticalScrollMode: MouseScrollActionMode
    public var verticalScrollLines: Int
    public var verticalScrollPixels: Int
    public var horizontalScrollMode: MouseScrollActionMode
    public var horizontalScrollLines: Int
    public var horizontalScrollPixels: Int

    public var horizontalActionPixels: Int {
        get { horizontalScrollPixels }
        set { horizontalScrollPixels = Self.clampedPixelCount(newValue) }
    }

    public init(
        invertWheelDirection: Bool = false,
        verticalScrollMode: MouseScrollActionMode = .macOSAccelerated,
        verticalScrollLines: Int = 3,
        verticalScrollPixels: Int = 48,
        horizontalActionPixels: Int = 32,
        horizontalScrollMode: MouseScrollActionMode = .pixelSteps,
        horizontalScrollActionMode: MouseScrollActionMode? = nil,
        horizontalScrollLines: Int? = nil,
        horizontalScrollPixels: Int? = nil
    ) {
        self.invertWheelDirection = invertWheelDirection
        self.verticalScrollMode = verticalScrollMode
        self.verticalScrollLines = MouseScrollSettings.clampedLineCount(verticalScrollLines)
        self.verticalScrollPixels = MouseScrollSettings.clampedPixelCount(verticalScrollPixels)
        self.horizontalScrollMode = Self.normalizedHorizontalMode(horizontalScrollActionMode ?? horizontalScrollMode)
        self.horizontalScrollLines = MouseScrollSettings.clampedLineCount(horizontalScrollLines ?? 3)
        self.horizontalScrollPixels = MouseScrollSettings.clampedPixelCount(horizontalScrollPixels ?? horizontalActionPixels)
    }

    private enum CodingKeys: String, CodingKey {
        case invertWheelDirection
        case verticalScrollMode
        case verticalScrollLines
        case verticalScrollPixels
        case horizontalActionPixels
        case horizontalScrollMode
        case horizontalScrollActionMode
        case horizontalScrollLines
        case horizontalScrollPixels
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        invertWheelDirection = try container.decodeIfPresent(Bool.self, forKey: .invertWheelDirection) ?? false
        verticalScrollMode = try container.decodeIfPresent(MouseScrollActionMode.self, forKey: .verticalScrollMode)
            ?? .macOSAccelerated
        verticalScrollLines = try MouseScrollSettings.clampedLineCount(
            container.decodeIfPresent(Int.self, forKey: .verticalScrollLines) ?? 3
        )
        verticalScrollPixels = try MouseScrollSettings.clampedPixelCount(
            container.decodeIfPresent(Int.self, forKey: .verticalScrollPixels) ?? 48
        )
        horizontalScrollMode = try Self.normalizedHorizontalMode(
            container.decodeIfPresent(MouseScrollActionMode.self, forKey: .horizontalScrollMode)
                ?? container.decodeIfPresent(MouseScrollActionMode.self, forKey: .horizontalScrollActionMode)
                ?? .pixelSteps
        )
        horizontalScrollLines = try MouseScrollSettings.clampedLineCount(
            container.decodeIfPresent(Int.self, forKey: .horizontalScrollLines) ?? 3
        )
        horizontalScrollPixels = try MouseScrollSettings.clampedPixelCount(
            container.decodeIfPresent(Int.self, forKey: .horizontalScrollPixels)
                ?? container.decodeIfPresent(Int.self, forKey: .horizontalActionPixels)
                ?? 32
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(invertWheelDirection, forKey: .invertWheelDirection)
        try container.encode(verticalScrollMode, forKey: .verticalScrollMode)
        try container.encode(verticalScrollLines, forKey: .verticalScrollLines)
        try container.encode(verticalScrollPixels, forKey: .verticalScrollPixels)
        try container.encode(horizontalScrollMode, forKey: .horizontalScrollMode)
        try container.encode(horizontalScrollLines, forKey: .horizontalScrollLines)
        try container.encode(horizontalScrollPixels, forKey: .horizontalScrollPixels)
    }

    public static var `default`: MouseScrollSettings {
        MouseScrollSettings()
    }

    public static func clampedLineCount(_ value: Int) -> Int {
        min(max(value, 1), 20)
    }

    public static func clampedPixelCount(_ value: Int) -> Int {
        min(max(value, 1), 240)
    }

    private static func normalizedHorizontalMode(_ mode: MouseScrollActionMode) -> MouseScrollActionMode {
        mode == .macOSAccelerated ? .pixelSteps : mode
    }
}
