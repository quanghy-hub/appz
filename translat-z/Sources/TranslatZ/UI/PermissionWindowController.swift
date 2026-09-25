import AppKit
import AppzPermissions

@MainActor
public final class PermissionWindowController: NSWindowController {
    public static let shared = PermissionWindowController()

    private lazy var internalController = AppzPermissionWindowController(coordinator: PermissionManager.shared.coordinator)

    public init() {
        super.init(window: nil)
    }

    @available(*, unavailable)
    public required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public var window: NSWindow? {
        get {
            internalController.window
        }
        set {
            super.window = newValue
        }
    }

    public func show() {
        AppzPermissionWindowController.show(coordinator: PermissionManager.shared.coordinator)
    }
}
