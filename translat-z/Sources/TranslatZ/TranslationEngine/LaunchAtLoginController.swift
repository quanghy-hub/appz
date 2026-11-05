import AppzFoundation
import Foundation

public protocol LaunchAtLoginControlling: Sendable {
    var isEnabled: Bool { get }
    func setEnabled(_ enabled: Bool) throws
}

public struct LaunchAtLoginController: LaunchAtLoginControlling {
    public typealias EnabledGetter = @Sendable () -> Bool
    public typealias EnabledSetter = @Sendable (Bool) throws -> Void

    private let getter: EnabledGetter
    private let setter: EnabledSetter

    public init(
        getter: @escaping EnabledGetter = { LaunchAtLoginManager.isAppServiceEnabled },
        setter: @escaping EnabledSetter = { try LaunchAtLoginManager.setAppServiceEnabled($0) }
    ) {
        self.getter = getter
        self.setter = setter
    }

    public var isEnabled: Bool {
        getter()
    }

    public func setEnabled(_ enabled: Bool) throws {
        try setter(enabled)
    }
}
