import Foundation

/// Mirrors gesture background/offline-translation.js DOWNLOAD_PLAN
enum OfflineDownloadPlan {
    static let engineBase = "https://github.com/browsermt/bergamot-translator/releases/download/v0.4.5"
    static let modelBase = "https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data"

    struct Item: Sendable {
        let key: String
        let url: URL
        let label: String
        let gz: Bool
        let sha256: String?
        let isText: Bool
    }

    static let pair = OfflinePair()

    static var items: [Item] {
        var list: [Item] = [
            Item(
                key: "engine.glue",
                url: URL(string: "\(engineBase)/bergamot-translator-worker.js")!,
                label: String(localized: "offline.label.glue"),
                gz: false,
                sha256: nil,
                isText: true
            ),
            Item(
                key: "engine.wasm",
                url: URL(string: "\(engineBase)/bergamot-translator-worker.wasm")!,
                label: String(localized: "offline.label.wasm"),
                gz: false,
                sha256: nil,
                isText: false
            ),
        ]
        // Model files for en-vi (mirrors PAIRS in gesture)
        list.append(Item(
            key: "\(pair.key):model",
            url: URL(string: "\(modelBase)\(pair.exportDir)/model.\(pair.filePrefix).intgemm.alphas.bin.gz")!,
            label: String(localized: "offline.label.model"),
            gz: true,
            sha256: pair.modelSha256,
            isText: false
        ))
        list.append(Item(
            key: "\(pair.key):lex",
            url: URL(string: "\(modelBase)\(pair.exportDir)/lex.50.50.\(pair.filePrefix).s2t.bin.gz")!,
            label: String(localized: "offline.label.lexicon"),
            gz: true,
            sha256: nil,
            isText: false
        ))
        list.append(Item(
            key: "\(pair.key):vocab",
            url: URL(string: "\(modelBase)\(pair.exportDir)/vocab.\(pair.filePrefix).spm.gz")!,
            label: String(localized: "offline.label.vocab"),
            gz: true,
            sha256: nil,
            isText: false
        ))
        return list
    }

    static var requiredKeys: [String] {
        items.map(\.key)
    }

    static var totalSteps: Int {
        items.count
    }
}
