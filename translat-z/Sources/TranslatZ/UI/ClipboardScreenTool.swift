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

    func captureContent(service: ScreenCaptureService? = nil) async -> (image: NSImage, data: Data?)? {
        let runner: ScreenCaptureService = if let service {
            service
        } else {
            await MainActor.run { ScreenCaptureService.shared }
        }
        switch self {
        case .window:
            return await runner.captureWindowContent(prefix: "TranslatZ-Capture")
        case .qr, .ocr, .image:
            return await runner.captureScreenRegionContent(prefix: "TranslatZ-Capture")
        }
    }

    func output(
        from capture: (image: NSImage, data: Data?),
        recognizeQR: (@Sendable (NSImage) async -> String?)? = nil,
        recognizeOCR: (@Sendable (NSImage) async -> String?)? = nil
    ) async -> ClipboardScreenToolOutput? {
        switch self {
        case .qr:
            let qrText: String? = if let recognizeQR {
                await recognizeQR(capture.image)
            } else {
                await (try? OCRManager.recognizeQRCode(in: capture.image))
            }
            guard let text = qrText?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty
            else {
                return nil
            }
            return .text(text)

        case .ocr:
            let ocrText: String? = if let recognizeOCR {
                await recognizeOCR(capture.image)
            } else {
                await (try? OCRManager.recognizeText(in: capture.image))
            }
            guard let text = ocrText?.trimmingCharacters(in: .whitespacesAndNewlines),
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
