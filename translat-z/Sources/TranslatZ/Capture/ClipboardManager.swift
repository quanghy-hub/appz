import AppKit
import UniformTypeIdentifiers

public enum ClipboardContent {
    case text(String)
    case image(NSImage, Data?)
    case fileURL(URL, isDirectory: Bool)
}

@MainActor
public class ClipboardManager: ObservableObject {
    private let pasteboard = NSPasteboard.general
    private var lastChangeCount: Int
    private var timer: Timer?
    public private(set) var isMonitoring = false

    public var onNewItem: ((ClipboardContent) -> Void)?

    public init() {
        lastChangeCount = pasteboard.changeCount
    }

    public func startMonitoring() {
        stopMonitoring()
        lastChangeCount = pasteboard.changeCount
        isMonitoring = true
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkPasteboard()
            }
        }
    }

    public func stopMonitoring() {
        timer?.invalidate()
        timer = nil
        isMonitoring = false
    }

    private func checkPasteboard() {
        let currentChangeCount = pasteboard.changeCount
        if currentChangeCount != lastChangeCount {
            lastChangeCount = currentChangeCount

            guard let content = readPasteboardContent() else { return }
            onNewItem?(content)
        }
    }

    public func writeToClipboard(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        // Update changeCount to avoid retriggering the watcher for the translated text we just wrote.
        lastChangeCount = pasteboard.changeCount
    }

    public func writeToClipboard(_ content: ClipboardContent) {
        ClipboardContentPasteboardWriter.write(content, to: pasteboard)
        lastChangeCount = pasteboard.changeCount
    }

    public func writeToClipboard(_ contents: [ClipboardContent]) {
        ClipboardContentPasteboardWriter.write(contents, to: pasteboard)
        lastChangeCount = pasteboard.changeCount
    }

    private func readPasteboardContent() -> ClipboardContent? {
        // 1. Check for image first (direct image data or image file)
        if let image = imageFromPasteboard() {
            return .image(image.image, image.data)
        }

        // 2. Check for non-image file URLs (documents, folders, etc.)
        if let fileContent = fileURLFromPasteboard() {
            return fileContent
        }

        // 3. Check for text
        if let newString = pasteboard.string(forType: .string), !newString.isEmpty {
            return .text(newString)
        }

        return nil
    }

    private func fileURLFromPasteboard() -> ClipboardContent? {
        // Read fileURL string safely without triggering sandbox security-scope resolution
        guard let urlString = pasteboard.string(forType: .fileURL),
              let fileURL = URL(string: urlString),
              fileURL.isFileURL
        else {
            return nil
        }

        // Image files are handled by imageFromPasteboard
        if let type = try? fileURL.resourceValues(forKeys: [.contentTypeKey]).contentType,
           type.conforms(to: .image)
        {
            return nil
        }

        let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey])
        return .fileURL(fileURL, isDirectory: values?.isDirectory == true)
    }

    private func imageFromPasteboard() -> (image: NSImage, data: Data?)? {
        if let pngData = pasteboard.data(forType: .png),
           let image = NSImage(data: pngData)
        {
            return (image, pngData)
        }

        if let tiffData = pasteboard.data(forType: .tiff),
           let image = NSImage(data: tiffData)
        {
            return (image, image.pngData)
        }

        if let urlString = pasteboard.string(forType: .fileURL),
           let fileURL = URL(string: urlString),
           fileURL.isFileURL,
           let type = try? fileURL.resourceValues(forKeys: [.contentTypeKey]).contentType,
           type.conforms(to: .image),
           let image = NSImage(contentsOf: fileURL)
        {
            return (image, image.pngData)
        }

        if let image = NSImage(pasteboard: pasteboard) {
            return (image, image.pngData)
        }

        return nil
    }
}
