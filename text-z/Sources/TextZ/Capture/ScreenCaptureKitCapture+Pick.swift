import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

@MainActor
extension ScreenCaptureKitCapture {
    /// Kết quả chọn vùng/cửa sổ cho quay video: cửa sổ sống (để dựng
    /// `SCContentFilter(desktopIndependentWindow:)`) hoặc vùng trên một
    /// display tính bằng pixel (để đặt `SCStreamConfiguration.sourceRect`).
    enum PickOutcome {
        case window(SCWindow, scale: CGFloat)
        case region(display: SCDisplay, pixelRect: CGRect)
        case cancelled
        case failed
    }

    /// Chọn cửa sổ/vùng bằng cùng overlay đóng băng như chụp ảnh tĩnh,
    /// nhưng trả về đối tượng sống thay vì ảnh đã chụp.
    static func pickWindow() async -> PickOutcome {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            return .failed
        }

        guard let display = display(for: content), let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == display.displayID
        }) ?? NSScreen.main else { return .failed }
        let scale = screen.backingScaleFactor

        let backdrop: CGImage
        do {
            let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int(CGFloat(display.width) * scale)
            config.height = Int(CGFloat(display.height) * scale)
            config.showsCursor = false
            backdrop = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            return .failed
        }

        let primaryHeight = NSScreen.screens.map(\.frame.maxY).max() ?? screen.frame.maxY
        let selection = await ScreenCaptureSelectionOverlay.present(
            backdrop: backdrop,
            screenFrame: screen.frame,
            windowMode: true,
            windows: content.windows,
            primaryHeight: primaryHeight
        )

        switch selection {
        case .cancelled:
            return .cancelled
        case let .region(rect):
            let pixelRect = pixelRect(
                forSelectionPoints: rect,
                displayFrame: screen.frame,
                imageSize: CGSize(width: CGFloat(display.width) * scale, height: CGFloat(display.height) * scale)
            )
            guard pixelRect.width >= 1, pixelRect.height >= 1 else { return .failed }
            return .region(display: display, pixelRect: pixelRect)
        case let .windowPick(point):
            guard let window = window(at: point, in: content) else {
                // Click trúng desktop (không cửa sổ): quay toàn bộ display.
                let full = CGRect(
                    origin: .zero,
                    size: CGSize(width: CGFloat(display.width) * scale, height: CGFloat(display.height) * scale)
                )
                return .region(display: display, pixelRect: full)
            }
            return .window(window, scale: scale)
        }
    }
}
