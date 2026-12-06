import AppKit
import Foundation

@MainActor
public final class ClipboardHistoryStore: ObservableObject {
    @Published public internal(set) var items: [ClipboardHistoryItem] = []
    @Published public private(set) var canUndoClear = false
    @Published public internal(set) var persistenceIssue: ClipboardHistoryPersistenceIssue?

    let diskStore: ClipboardHistoryDiskStore
    let thumbnailCache = NSCache<NSString, NSImage>()
    var limit: Int
    var lastClearedItems: [ClipboardHistoryItem] = []

    /// Per-image cap: an image larger than this is skipped instead of being written to disk.
    public static let defaultMaximumImageBytes = 20 * 1024 * 1024
    /// Total cap across all stored images; oldest unpinned entries are evicted when it is exceeded.
    public static let defaultMaximumTotalImageBytes = 200 * 1024 * 1024

    public let maximumImageBytes: Int
    public let maximumTotalImageBytes: Int

    public func waitForWriteToComplete() {
        diskStore.waitForWriteToComplete()
    }

    public func suspendIOQueueForTesting() {
        diskStore.suspendIOQueueForTesting()
    }

    public func resumeIOQueueForTesting() {
        diskStore.resumeIOQueueForTesting()
    }

    public var simulateImageWriteFailureForTesting: Bool {
        get { diskStore.simulateImageWriteFailure }
        set { diskStore.simulateImageWriteFailure = newValue }
    }

    public init(
        limit: Int = 100,
        storageDirectory: URL? = nil,
        fileManager: FileManager = .default,
        maximumImageBytes: Int = ClipboardHistoryStore.defaultMaximumImageBytes,
        maximumTotalImageBytes: Int = ClipboardHistoryStore.defaultMaximumTotalImageBytes
    ) {
        self.limit = max(1, limit)
        self.maximumImageBytes = max(1, maximumImageBytes)
        self.maximumTotalImageBytes = max(1, maximumTotalImageBytes)
        thumbnailCache.countLimit = 100
        diskStore = ClipboardHistoryDiskStore(
            storageDirectory: storageDirectory,
            fileManager: fileManager
        )

        createStorageDirectories()
        load()
    }

    public func updateLimit(_ limit: Int) {
        self.limit = max(1, limit)
        let removedItems = enforceLimit()
        save { [weak self] in
            self?.removeImageFiles(for: removedItems)
        }
    }

    public func add(_ content: ClipboardContent) {
        switch content {
        case let .text(text):
            addText(text, origin: .clipboard)
        case let .image(image, data):
            addImage(image, data: data)
        case let .fileURL(url, isDirectory):
            addFileURL(url, isDirectory: isDirectory)
        }
    }

    public func addOCRText(_ text: String) {
        addText(text, origin: .ocr)
    }

    public func togglePin(_ item: ClipboardHistoryItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].isPinned.toggle()
        sortItems()
        save()
    }

    public func delete(_ item: ClipboardHistoryItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let removed = items.remove(at: index)
        save { [weak self] in
            self?.removeImageFile(for: removed)
        }
    }

    public func markUsed(_ item: ClipboardHistoryItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].lastUsedAt = Date()
        sortItems()
        save()
    }

    public func clearUnpinned() {
        let removed = items.filter { !$0.isPinned }
        guard !removed.isEmpty else { return }
        removeImageFiles(for: lastClearedItems)
        lastClearedItems = removed
        canUndoClear = true
        items.removeAll { !$0.isPinned }
        save()
    }

    public func undoClear() {
        guard !lastClearedItems.isEmpty else { return }
        let existingIDs = Set(items.map(\.id))
        items.append(contentsOf: lastClearedItems.filter { !existingIDs.contains($0.id) })
        lastClearedItems = []
        canUndoClear = false
        sortItems()
        let removedItems = enforceLimit()
        save { [weak self] in
            self?.removeImageFiles(for: removedItems)
        }
    }

    public func content(for item: ClipboardHistoryItem) -> ClipboardContent? {
        switch item.kind {
        case .text:
            guard let text = item.text else { return nil }
            return .text(text)
        case .image:
            guard let image = image(for: item),
                  let imageFileName = item.imageFileName
            else {
                return nil
            }
            let data = diskStore.imageData(for: imageFileName)
            return .image(image, data)
        case .file, .folder:
            guard let filePath = item.filePath else { return nil }
            return .fileURL(URL(fileURLWithPath: filePath), isDirectory: item.kind == .folder)
        }
    }

    public func copy(_ item: ClipboardHistoryItem, using clipboardManager: (any ClipboardContentWriting)? = nil) {
        guard let content = content(for: item) else { return }

        if let clipboardManager {
            clipboardManager.writeToClipboard(content)
            return
        }

        ClipboardContentPasteboardWriter.write(content)
    }
}
