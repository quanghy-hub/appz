import AppKit
import AppzClipboard
import Foundation
import os.log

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
            L10n.string("clipz.tool.qr")
        case .ocr:
            L10n.string("clipz.tool.ocr")
        case .image:
            L10n.string("clipz.tool.image")
        case .window:
            L10n.string("clipz.tool.window")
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
            let qrText: String?
            if let recognizeQR {
                qrText = await recognizeQR(capture.image)
            } else {
                do {
                    qrText = try await OCRManager.recognizeQRCode(in: capture.image)
                } catch {
                    os_log(.error, log: clipboardLog, "QR recognition failed: %{public}@", error.localizedDescription)
                    qrText = nil
                }
            }
            guard let text = qrText?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty
            else {
                return nil
            }
            return .text(text)

        case .ocr:
            let ocrText: String?
            if let recognizeOCR {
                ocrText = await recognizeOCR(capture.image)
            } else {
                do {
                    ocrText = try await OCRManager.recognizeText(in: capture.image)
                } catch {
                    os_log(.error, log: clipboardLog, "OCR recognition failed: %{public}@", error.localizedDescription)
                    ocrText = nil
                }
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
