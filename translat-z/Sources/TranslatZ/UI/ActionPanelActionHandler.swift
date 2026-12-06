import AppKit
import AppzClipboard
import Foundation

public enum ActionPanelError: LocalizedError, Equatable {
    case imageEncodingFailed
    case downloadsDirectoryUnavailable

    public var errorDescription: String? {
        switch self {
        case .imageEncodingFailed:
            L10n.string("action.error.imageEncodingFailed")
        case .downloadsDirectoryUnavailable:
            L10n.string("action.error.downloadsUnavailable.short")
        }
    }
}

@MainActor
public struct ActionPanelActionHandler {
    public static func copyText(_ text: String, panelActions: PanelActions?, fallbackPasteboard: NSPasteboard? = nil) {
        if let panelActions {
            panelActions.clipboardManager.writeToClipboard(text)
            panelActions.clipboardHistoryStore?.add(.text(text))
        } else if let fallbackPasteboard {
            fallbackPasteboard.clearContents()
            fallbackPasteboard.setString(text, forType: .string)
        } else {
            SelectionManager.copyText(text)
        }
    }

    public static func copyImage(_ image: NSImage, data: Data?, panelActions: PanelActions?, fallbackPasteboard: NSPasteboard? = nil) {
        if let panelActions {
            panelActions.clipboardManager.writeToClipboard(.image(image, data))
            panelActions.clipboardHistoryStore?.add(.image(image, data))
        } else if let fallbackPasteboard {
            fallbackPasteboard.clearContents()
            if let data = data ?? image.pngData {
                fallbackPasteboard.setData(data, forType: .png)
            }
        } else {
            SelectionManager.copyImage(image, data: data)
        }
    }

    @discardableResult
    public static func saveImage(
        _ image: NSImage,
        data: Data?,
        destinationDirectory: URL? = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first,
        write: (Data, URL) throws -> Void = { data, url in try data.write(to: url) }
    ) throws -> URL {
        guard let imageData = data ?? image.pngData else {
            throw ActionPanelError.imageEncodingFailed
        }
        guard let destinationDirectory else {
            throw ActionPanelError.downloadsDirectoryUnavailable
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let fileName = "TranslatZ-\(formatter.string(from: Date())).png"
        let fileURL = destinationDirectory.appendingPathComponent(fileName)
        try write(imageData, fileURL)
        return fileURL
    }

    public struct OCRCallbacks {
        public var onSearch: (String) -> Void
        public var onSearchImages: () -> Void
        public var onTranslate: (String) -> Void

        public init(
            onSearch: @escaping (String) -> Void,
            onSearchImages: @escaping () -> Void,
            onTranslate: @escaping (String) -> Void
        ) {
            self.onSearch = onSearch
            self.onSearchImages = onSearchImages
            self.onTranslate = onTranslate
        }
    }

    public static func processOCRResult(
        recognizedText: String,
        shouldSearch: Bool,
        panelActions: PanelActions?,
        callbacks: OCRCallbacks
    ) {
        if !recognizedText.isEmpty, let panelActions {
            panelActions.clipboardManager.writeToClipboard(recognizedText)
            panelActions.clipboardHistoryStore?.addOCRText(recognizedText)
        }

        if shouldSearch {
            if recognizedText.isEmpty {
                callbacks.onSearchImages()
            } else {
                callbacks.onSearch(recognizedText)
            }
        } else if !recognizedText.isEmpty {
            callbacks.onTranslate(recognizedText)
        }
    }
}
