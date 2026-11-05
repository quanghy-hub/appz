import AppKit
import Foundation

@MainActor
public final class ClipboardHistoryStore: ObservableObject {
    @Published public private(set) var items: [ClipboardHistoryItem] = []
    @Published public private(set) var canUndoClear = false
    @Published public private(set) var persistenceIssue: ClipboardHistoryPersistenceIssue?

    private let diskStore: ClipboardHistoryDiskStore
    private let thumbnailCache = NSCache<NSString, NSImage>()
    private var limit: Int
    private var lastClearedItems: [ClipboardHistoryItem] = []

    public func waitForWriteToComplete() {
        diskStore.waitForWriteToComplete()
    }

    func suspendIOQueueForTesting() {
        diskStore.suspendIOQueueForTesting()
    }

    func resumeIOQueueForTesting() {
        diskStore.resumeIOQueueForTesting()
    }

    var simulateImageWriteFailureForTesting: Bool {
        get { diskStore.simulateImageWriteFailure }
        set { diskStore.simulateImageWriteFailure = newValue }
    }

    public init(limit: Int = 100, storageDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.limit = max(1, limit)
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

    public func image(for item: ClipboardHistoryItem) -> NSImage? {
        guard let imageFileName = item.imageFileName else { return nil }
        return diskStore.image(for: imageFileName)
    }

    public func cachedThumbnail(for item: ClipboardHistoryItem, maxPixelSize: CGFloat = 96) -> NSImage? {
        guard let imageFileName = item.imageFileName else { return nil }
        let keyString = "\(imageFileName)-\(Int(maxPixelSize))"
        return thumbnailCache.object(forKey: keyString as NSString)
    }

    public func thumbnail(for item: ClipboardHistoryItem, maxPixelSize: CGFloat = 96) -> NSImage? {
        guard let imageFileName = item.imageFileName else { return nil }
        let keyString = "\(imageFileName)-\(Int(maxPixelSize))"
        if let cached = thumbnailCache.object(forKey: keyString as NSString) {
            return cached
        }
        guard let image = diskStore.thumbnail(for: imageFileName, maxPixelSize: maxPixelSize) else {
            return nil
        }
        thumbnailCache.setObject(image, forKey: keyString as NSString)
        return image
    }

    public func thumbnail(for item: ClipboardHistoryItem, maxPixelSize: CGFloat = 96) async -> NSImage? {
        guard let imageFileName = item.imageFileName else { return nil }
        let keyString = "\(imageFileName)-\(Int(maxPixelSize))"
        if let cached = thumbnailCache.object(forKey: keyString as NSString) {
            return cached
        }
        let loaded = await withCheckedContinuation { continuation in
            diskStore.loadThumbnailAsync(fileName: imageFileName, maxPixelSize: maxPixelSize) { image in
                continuation.resume(returning: image)
            }
        }
        if let loaded {
            thumbnailCache.setObject(loaded, forKey: keyString as NSString)
        }
        return loaded
    }

    public func loadThumbnail(for item: ClipboardHistoryItem, maxPixelSize: CGFloat = 96) async -> NSImage? {
        await thumbnail(for: item, maxPixelSize: maxPixelSize)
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

    public func copy(_ item: ClipboardHistoryItem, using clipboardManager: ClipboardManager? = nil) {
        guard let content = content(for: item) else { return }

        if let clipboardManager {
            clipboardManager.writeToClipboard(content)
            return
        }

        ClipboardContentPasteboardWriter.write(content)
    }
}

private extension ClipboardHistoryStore {
    func addText(_ rawText: String, origin: ClipboardHistoryOrigin) {
        guard let text = ClipboardHistoryItemFactory.normalizedText(rawText) else { return }

        let hash = ClipboardHistoryItemFactory.textHash(text, origin: origin)
        if bumpExistingItem(withHash: hash) {
            return
        }

        items.insert(ClipboardHistoryItemFactory.textItem(text: text, origin: origin, isTruncated: rawText.count > 50000), at: 0)
        let removedItems = enforceLimit()
        save { [weak self] in
            self?.removeImageFiles(for: removedItems)
        }
    }

    func addImage(_ image: NSImage, data rawData: Data?) {
        guard let data = rawData ?? image.clipboardPNGData,
              !data.isEmpty
        else {
            return
        }

        let hash = ClipboardHistoryItemFactory.imageHash(data)
        if bumpExistingItem(withHash: hash) {
            return
        }

        let fileName = "\(UUID().uuidString).png"

        let newItem = ClipboardHistoryItemFactory.imageItem(image: image, data: data, fileName: fileName)
        let itemID = newItem.id

        items.insert(newItem, at: 0)
        let removedItems = enforceLimit()
        save { [weak self] in
            self?.removeImageFiles(for: removedItems)
        }

        diskStore.writeImageDataAsync(data, fileName: fileName) { [weak self] issue in
            guard let self else { return }
            if let issue {
                persistenceIssue = issue
                items.removeAll { $0.id == itemID }
                save()
            }
        }
    }

    func addFileURL(_ url: URL, isDirectory: Bool) {
        let normalizedURL = url.standardizedFileURL
        let path = normalizedURL.path
        guard !path.isEmpty else { return }

        let hash = ClipboardHistoryItemFactory.fileHash(path: path, isDirectory: isDirectory)
        if bumpExistingItem(withHash: hash) {
            return
        }

        let displayName = diskStore.displayName(atPath: path)
        items.insert(
            ClipboardHistoryItemFactory.fileItem(
                path: path,
                displayName: displayName,
                isDirectory: isDirectory
            ),
            at: 0
        )
        let removedItems = enforceLimit()
        save { [weak self] in
            self?.removeImageFiles(for: removedItems)
        }
    }

    func bumpExistingItem(withHash hash: String) -> Bool {
        guard let index = items.firstIndex(where: { $0.contentHash == hash }) else {
            return false
        }

        items[index].lastUsedAt = Date()
        sortItems()
        save()
        return true
    }

    @discardableResult
    func enforceLimit() -> [ClipboardHistoryItem] {
        let unpinned = items.filter { !$0.isPinned }.sorted {
            ($0.lastUsedAt ?? $0.createdAt) > ($1.lastUsedAt ?? $1.createdAt)
        }
        guard unpinned.count > limit else {
            sortItems()
            return []
        }

        let idsToRemove = Set(unpinned.dropFirst(limit).map(\.id))
        let removedItems = items.filter { idsToRemove.contains($0.id) }
        items.removeAll { idsToRemove.contains($0.id) }
        sortItems()
        return removedItems
    }

    func sortItems() {
        items.sort {
            if $0.isPinned != $1.isPinned {
                return $0.isPinned && !$1.isPinned
            }
            let date0 = $0.lastUsedAt ?? $0.createdAt
            let date1 = $1.lastUsedAt ?? $1.createdAt
            return date0 > date1
        }
    }

    func createStorageDirectories() {
        if let issue = diskStore.createDirectories() {
            persistenceIssue = issue
        }
    }

    func load() {
        var didDropItems = false
        switch diskStore.loadManifest() {
        case .missing:
            return
        case let .unreadable(detail):
            persistenceIssue = .manifestUnreadable(detail)
            return
        case let .corrupt(detail):
            persistenceIssue = .manifestCorrupt(detail)
            return
        case let .loaded(decoded):
            items = decoded.filter { item in
                guard item.kind == .image else { return true }
                guard let imageFileName = item.imageFileName else { return false }
                return diskStore.imageExists(fileName: imageFileName)
            }
            didDropItems = items.count < decoded.count
            let validImageNames = Set(items.compactMap(\.imageFileName))
            diskStore.cleanupOrphanedImages(validImageNames: validImageNames)
        }

        let removedItems = enforceLimit()
        if didDropItems || !removedItems.isEmpty {
            save { [weak self] in
                self?.removeImageFiles(for: removedItems)
            }
        }
    }

    func save(afterSuccessfulWrite: (@MainActor @Sendable () -> Void)? = nil) {
        let immediateIssue = diskStore.writeManifest(items: items) { [weak self] issue in
            guard let self else { return }
            if let issue {
                persistenceIssue = issue
            } else {
                afterSuccessfulWrite?()
            }
        }
        if let immediateIssue {
            persistenceIssue = immediateIssue
        }
    }

    func removeImageFile(for item: ClipboardHistoryItem) {
        guard let imageFileName = item.imageFileName else { return }
        if let issue = diskStore.removeImageFile(fileName: imageFileName) {
            persistenceIssue = issue
        }
    }

    func removeImageFiles(for items: [ClipboardHistoryItem]) {
        items.forEach(removeImageFile)
    }
}
