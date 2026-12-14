import AppKit
import Foundation

enum TestHelpers {
    static func temporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TextZTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func makeTestImage(width: CGFloat = 8, height: CGFloat = 8) -> NSImage {
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        image.unlockFocus()
        return image
    }

    static func makePNGImage(width: Int = 10, height: Int = 10) -> NSImage {
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        image.unlockFocus()
        return image
    }

    /// 10x10 red PNG data, for tests that need real PNG bytes.
    static func makePNGData() -> Data {
        makePNGImage().pngDataForTest!
    }

    @discardableResult
    @MainActor
    static func waitUntil(
        timeout: TimeInterval = 3.0,
        _ condition: () -> Bool
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        return condition()
    }

    /// Async variant for tests that await tasks: yields until `condition` holds or `timeout` elapses.
    @discardableResult
    static func eventually(timeout: TimeInterval = 3.0, _ condition: @Sendable () async -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await condition() {
                return true
            }
            await Task.yield()
            try? await Task.sleep(nanoseconds: 2_000_000) // sub-allow: polling interval inside the wait helper itself
        }
        return await condition()
    }
}

extension NSImage {
    var pngDataForTest: Data? {
        guard let tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffRepresentation)
        else {
            return nil
        }

        return bitmap.representation(using: .png, properties: [:])
    }
}
