import AppKit
import Foundation

enum ClipboardScreenTool: String, CaseIterable, Identifiable {
    case qr
    case ocr
    case image
    case window

    var id: String {
        rawValue
    }

    var systemImage: String {
        switch self {
        case .qr:
            "qrcode.viewfinder"
        case .ocr:
            "text.viewfinder"
        case .image:
            "camera.viewfinder"
        case .window:
            "rectangle.inset.filled.and.person.filled"
        }
    }

    var help: String {
        switch self {
        case .qr:
            "Scan QR from screen"
        case .ocr:
            "OCR screen region"
        case .image:
            "Capture screen region"
        case .window:
            "Capture app window"
        }
    }

    func captureContent() async -> (image: NSImage, data: Data?)? {
        switch self {
        case .window:
            await ScreenCaptureService.shared.captureWindowContent(prefix: "TranslatZ-Capture")
        case .qr, .ocr, .image:
            await ScreenCaptureService.shared.captureScreenRegionContent(prefix: "TranslatZ-Capture")
        }
    }

    func output(from capture: (image: NSImage, data: Data?)) async -> ClipboardScreenToolOutput? {
        switch self {
        case .qr:
            guard let text = await (try? OCRManager.recognizeQRCode(in: capture.image))?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !text.isEmpty
            else {
                return nil
            }
            return .text(text)

        case .ocr:
            guard let text = await (try? OCRManager.recognizeText(in: capture.image))?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !text.isEmpty
            else {
                return nil
            }
            return .text(text)

        case .image, .window:
            return .image(capture.image, capture.data)
        }
    }
}

enum ClipboardScreenToolOutput {
    case text(String)
    case image(NSImage, Data?)
}
