import Foundation
import SwiftUI

public struct PermissionItem: Identifiable, Sendable {
    public let id: String
    public let type: MacPermissionType
    public let title: String
    public let description: String
    public let iconSystemName: String
    public let isRequired: Bool

    public init(
        id: String? = nil,
        type: MacPermissionType,
        title: String,
        description: String,
        iconSystemName: String,
        isRequired: Bool = true
    ) {
        self.id = id ?? String(describing: type)
        self.type = type
        self.title = title
        self.description = description
        self.iconSystemName = iconSystemName
        self.isRequired = isRequired
    }
}

public struct AppIdentity: Sendable {
    public let name: String
    public let subtitle: String
    public let iconSystemName: String
    public let gradientColors: [Color]

    public init(
        name: String,
        subtitle: String = "Để sử dụng đầy đủ các tính năng, vui lòng cấp các quyền dưới đây.",
        iconSystemName: String,
        gradientColors: [Color] = [.blue, .purple]
    ) {
        self.name = name
        self.subtitle = subtitle
        self.iconSystemName = iconSystemName
        self.gradientColors = gradientColors
    }
}
