#if DEBUG
    import AppKit

    public enum UIDebugCaptureSource: Sendable {
        case region
        case window

        var menuTitle: String {
            switch self {
            case .region:
                "AI UI Debug"
            case .window:
                "AI UI Debug Window"
            }
        }

        var toolbarTitle: String {
            switch self {
            case .region:
                "Capture UI"
            case .window:
                "Capture Window"
            }
        }

        var systemImage: String {
            switch self {
            case .region:
                "camera.viewfinder"
            case .window:
                "rectangle.inset.filled.and.person.filled"
            }
        }

        typealias CaptureHandler = @Sendable (String) async -> (image: NSImage, data: Data?)?

        func captureContent(
            regionCapture: CaptureHandler = { await ScreenCaptureService.shared.captureScreenRegionContent(prefix: $0) },
            windowCapture: CaptureHandler = { await ScreenCaptureService.shared.captureWindowContent(prefix: $0) }
        ) async -> (image: NSImage, data: Data?)? {
            switch self {
            case .region:
                await regionCapture("TranslatZ-UIDebug")
            case .window:
                await windowCapture("TranslatZ-UIDebug")
            }
        }
    }
#endif
