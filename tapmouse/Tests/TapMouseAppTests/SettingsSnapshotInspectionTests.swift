import AppKit
import AppzUI
import SwiftUI
import TapMouseCore
import XCTest

/// Renders every settings section offscreen into an `NSWindow` and inspects the AppKit view tree
/// as text. No screen capture or Accessibility permission is involved: the window is never shown
/// on screen, and the dump only reads the local view hierarchy.
///
/// Each section is rendered at every inspection size in both light and dark appearance. PNG
/// snapshots and text dumps are always written to `SNAPSHOT_DIR` when set, otherwise to
/// `NSTemporaryDirectory()/tapmouse-snapshots`, together with an `index.txt` listing them.
///
/// When `SNAPSHOT_BASELINE_DIR` is set, every rendered PNG is additionally compared pixel by pixel
/// (with a small per-channel tolerance) against the same-named baseline in that directory.
@MainActor
final class SettingsSnapshotInspectionTests: XCTestCase {
    private struct SectionCase {
        let section: SettingsSection
        let slug: String
        let header: String
    }

    private struct RenderSize {
        let size: CGSize
        let slug: String
    }

    private struct AppearanceCase {
        let name: NSAppearance.Name
        let slug: String
    }

    private struct RenderResult {
        let dump: String
        let pngURL: URL
        let textURL: URL
    }

    private struct PixelImage {
        let width: Int
        let height: Int
        let bytes: [UInt8]
    }

    private enum SnapshotError: Error, CustomStringConvertible {
        case unreadablePNG(URL)
        case cannotCreateBitmap(width: Int, height: Int)

        var description: String {
            switch self {
            case let .unreadablePNG(url):
                "could not decode PNG at \(url.path)"
            case let .cannotCreateBitmap(width, height):
                "could not create a \(width)x\(height) RGBA bitmap"
            }
        }
    }

    private let sections: [SectionCase] = [
        SectionCase(section: .mouse, slug: "mouse", header: "Mouse"),
        SectionCase(section: .trackpad, slug: "trackpad", header: "Trackpad"),
        SectionCase(section: .edge, slug: "edge", header: "Edge Zones"),
        SectionCase(section: .tuning, slug: "tuning", header: "Tuning"),
        SectionCase(section: .about, slug: "about", header: "About")
    ]

    private let renderSizes: [RenderSize] = [
        RenderSize(size: CGSize(width: 900, height: 700), slug: "900x700"),
        RenderSize(size: CGSize(width: 1100, height: 800), slug: "1100x800"),
        RenderSize(
            size: CGSize(
                width: AppzPanelMetrics.standardSettingsMinWidth,
                height: AppzPanelMetrics.standardSettingsMinHeight
            ),
            slug: "\(Int(AppzPanelMetrics.standardSettingsMinWidth))x\(Int(AppzPanelMetrics.standardSettingsMinHeight))"
        )
    ]

    private let appearances: [AppearanceCase] = [
        AppearanceCase(name: .aqua, slug: "light"),
        AppearanceCase(name: .darkAqua, slug: "dark")
    ]

    /// Per-channel tolerance (0...255) allowed before a pixel counts as different from its baseline.
    private let baselinePixelTolerance = 2

    func testSettingsSectionsRenderIntoInspectedViewTree() throws {
        defer { PermissionManager.shared.stopMonitoring() }
        let snapshotDirectory = try makeSnapshotDirectory()
        let baselineDirectory = baselineDirectoryFromEnvironment()
        let viewModel = SettingsViewModel(
            config: AppConfig(),
            actionRunner: ActionRunner(scheduler: ManualScheduler())
        ) { _ in }
        var renderedFiles: [String] = []

        for section in sections {
            for renderSize in renderSizes {
                for appearance in appearances {
                    let result = try render(
                        section: section,
                        size: renderSize,
                        appearance: appearance,
                        viewModel: viewModel,
                        snapshotDirectory: snapshotDirectory
                    )
                    renderedFiles.append(result.pngURL.lastPathComponent)
                    renderedFiles.append(result.textURL.lastPathComponent)

                    let label = "tab=\(section.slug) size=\(renderSize.slug) appearance=\(appearance.slug)"
                    XCTAssertFalse(result.dump.isEmpty, "\(label): empty view-tree dump")
                    if section.section == .mouse {
                        XCTAssertTrue(
                            result.dump.contains(section.header),
                            "\(label): dump must contain the section header \(section.header)"
                        )
                    }
                    XCTAssertTrue(
                        FileManager.default.fileExists(atPath: result.pngURL.path),
                        "\(label): PNG snapshot missing"
                    )
                    let pngSize = try FileManager.default.attributesOfItem(atPath: result.pngURL.path)[.size] as? Int ?? 0
                    XCTAssertGreaterThan(pngSize, 1024, "\(label): PNG snapshot must be > 1 KB")

                    if let baselineDirectory {
                        assertMatchesBaseline(
                            pngURL: result.pngURL,
                            label: label,
                            baselineDirectory: baselineDirectory
                        )
                    }
                }
            }
        }

        try writeIndex(renderedFiles, to: snapshotDirectory)
    }

    // MARK: - Rendering

    private func render(
        section: SectionCase,
        size: RenderSize,
        appearance: AppearanceCase,
        viewModel: SettingsViewModel,
        snapshotDirectory: URL
    ) throws -> RenderResult {
        viewModel.selectedSection = section.section
        let snapshotName = "\(section.slug)-\(size.slug)-\(appearance.slug)"

        let hostingView = NSHostingView(rootView: SettingsView(viewModel: viewModel))
        // Keep the requested inspection size: the default sizing options let AppKit shrink the
        // window to SwiftUI's intrinsic size as soon as the run loop spins.
        hostingView.sizingOptions = []
        hostingView.frame = CGRect(origin: .zero, size: size.size)

        let window = NSWindow(
            contentRect: hostingView.frame,
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let resolvedAppearance = NSAppearance(named: appearance.name)
        window.appearance = resolvedAppearance
        hostingView.appearance = resolvedAppearance
        window.contentView = hostingView
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFront(nil)
        hostingView.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()

        defer {
            window.orderOut(nil)
            window.contentView = nil
            window.isReleasedWhenClosed = false
            window.close()
        }

        XCTAssertEqual(
            hostingView.effectiveAppearance.name,
            appearance.name,
            "\(snapshotName): requested appearance was not applied"
        )

        let dump = dumpViewTree(hostingView)
        let pngURL = snapshotDirectory.appendingPathComponent("\(snapshotName).png")
        let textURL = snapshotDirectory.appendingPathComponent("\(snapshotName).txt")

        guard let bitmap = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) else {
            XCTFail("\(snapshotName): could not create bitmap rep")
            return RenderResult(dump: dump, pngURL: pngURL, textURL: textURL)
        }
        hostingView.cacheDisplay(in: hostingView.bounds, to: bitmap)
        guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
            XCTFail("\(snapshotName): could not encode PNG")
            return RenderResult(dump: dump, pngURL: pngURL, textURL: textURL)
        }
        try pngData.write(to: pngURL)
        try dump.write(to: textURL, atomically: true, encoding: .utf8)

        return RenderResult(dump: dump, pngURL: pngURL, textURL: textURL)
    }

    private func makeSnapshotDirectory() throws -> URL {
        let directory = if let configured = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], !configured.isEmpty {
            URL(fileURLWithPath: configured, isDirectory: true)
        } else {
            URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("tapmouse-snapshots", isDirectory: true)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func baselineDirectoryFromEnvironment() -> URL? {
        guard let configured = ProcessInfo.processInfo.environment["SNAPSHOT_BASELINE_DIR"], !configured.isEmpty else {
            return nil
        }
        return URL(fileURLWithPath: configured, isDirectory: true)
    }

    private func writeIndex(_ files: [String], to directory: URL) throws {
        let contents = files.sorted().joined(separator: "\n") + "\n"
        try contents.write(
            to: directory.appendingPathComponent("index.txt"),
            atomically: true,
            encoding: .utf8
        )
    }

    // MARK: - Baseline comparison

    private func assertMatchesBaseline(
        pngURL: URL,
        label: String,
        baselineDirectory: URL
    ) {
        let baselineURL = baselineDirectory.appendingPathComponent(pngURL.lastPathComponent)
        guard FileManager.default.fileExists(atPath: baselineURL.path) else {
            XCTFail("\(label): baseline missing at \(baselineURL.path)")
            return
        }

        do {
            let actual = try decodePNG(pngURL)
            let baseline = try decodePNG(baselineURL)
            if let difference = describeDifference(
                actual: actual,
                baseline: baseline,
                tolerance: baselinePixelTolerance
            ) {
                XCTFail("\(label): PNG differs from baseline \(baselineURL.lastPathComponent): \(difference)")
            }
        } catch {
            XCTFail("\(label): could not compare \(pngURL.lastPathComponent) with baseline: \(error)")
        }
    }

    private func decodePNG(_ url: URL) throws -> PixelImage {
        guard let data = try? Data(contentsOf: url),
              let representation = NSBitmapImageRep(data: data),
              let image = representation.cgImage
        else {
            throw SnapshotError.unreadablePNG(url)
        }

        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drewImage = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return false
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drewImage else {
            throw SnapshotError.cannotCreateBitmap(width: width, height: height)
        }
        return PixelImage(width: width, height: height, bytes: bytes)
    }

    private func describeDifference(actual: PixelImage, baseline: PixelImage, tolerance: Int) -> String? {
        guard actual.width == baseline.width, actual.height == baseline.height else {
            return "size \(actual.width)x\(actual.height) does not match baseline \(baseline.width)x\(baseline.height)"
        }

        var differingPixels = 0
        var maximumDelta = 0
        var firstDifference: String?

        actual.bytes.withUnsafeBytes { actualBuffer in
            baseline.bytes.withUnsafeBytes { baselineBuffer in
                guard let actualRaw = actualBuffer.baseAddress,
                      let baselineRaw = baselineBuffer.baseAddress
                else {
                    return
                }
                let actualBytes = actualRaw.assumingMemoryBound(to: UInt8.self)
                let baselineBytes = baselineRaw.assumingMemoryBound(to: UInt8.self)
                let rowBytes = actual.width * 4

                for y in 0 ..< actual.height {
                    let rowOffset = y * rowBytes
                    // Most rows are identical: skip the per-pixel loop entirely for them.
                    if memcmp(actualBytes + rowOffset, baselineBytes + rowOffset, rowBytes) == 0 {
                        continue
                    }
                    for x in 0 ..< actual.width {
                        let offset = rowOffset + x * 4
                        var pixelDiffers = false
                        for channel in 0 ..< 4 {
                            let delta = abs(Int(actualBytes[offset + channel]) - Int(baselineBytes[offset + channel]))
                            maximumDelta = max(maximumDelta, delta)
                            if delta > tolerance {
                                pixelDiffers = true
                            }
                        }
                        if pixelDiffers {
                            differingPixels += 1
                            if firstDifference == nil {
                                firstDifference = "first at (\(x), \(y)): actual RGBA \(rgba(actual, at: offset)), baseline RGBA \(rgba(baseline, at: offset))"
                            }
                        }
                    }
                }
            }
        }

        guard differingPixels > 0 else { return nil }
        return "\(differingPixels) pixel(s) differ beyond tolerance \(tolerance), maximum channel delta \(maximumDelta); \(firstDifference ?? "")"
    }

    private func rgba(_ image: PixelImage, at offset: Int) -> String {
        "(\(image.bytes[offset]), \(image.bytes[offset + 1]), \(image.bytes[offset + 2]), \(image.bytes[offset + 3]))"
    }

    // MARK: - View-tree dump

    private func dumpViewTree(_ root: NSView) -> String {
        var lines: [String] = []

        func walk(_ view: NSView, depth: Int) {
            let frameInWindow = view.convert(view.bounds, to: nil)
            let label = view.accessibilityLabel()

            if !frameInWindow.isEmpty || label != nil {
                lines.append(describe(view, frameInWindow: frameInWindow, depth: depth))
            }

            for subview in view.subviews {
                walk(subview, depth: depth + 1)
            }
        }

        walk(root, depth: 0)
        return lines.joined(separator: "\n") + "\n"
    }

    private func describe(_ view: NSView, frameInWindow: NSRect, depth: Int) -> String {
        let indent = String(repeating: "  ", count: depth)
        var fields: [String] = []
        fields
            .append(
                "frame=(\(format(frameInWindow.origin.x)), \(format(frameInWindow.origin.y)), \(format(frameInWindow.width)), \(format(frameInWindow.height)))"
            )

        if let role = view.accessibilityRole() {
            fields.append("role=\(role.rawValue)")
        }
        if let label = view.accessibilityLabel(), !label.isEmpty {
            fields.append("label=\(oneLine(label))")
        }
        if let value = view.accessibilityValue() {
            let text = oneLine(String(describing: value))
            if !text.isEmpty, text != "nil" {
                fields.append("value=\(text)")
            }
        }
        if let control = view as? NSControl {
            if let button = control as? NSButton {
                fields.append("title=\(oneLine(button.title))")
            }
            if let segmented = control as? NSSegmentedControl {
                let labels = (0 ..< segmented.segmentCount).map { oneLine(segmented.label(forSegment: $0) ?? "") }
                fields.append("segments=[\(labels.joined(separator: ", "))]")
                fields.append("selected=\(segmented.selectedSegment)")
            }
            if !control.stringValue.isEmpty {
                fields.append("stringValue=\(oneLine(control.stringValue))")
            }
            fields.append("enabled=\(control.isEnabled)")
            fields.append("hidden=\(control.isHidden)")
        }

        return "\(indent)\(type(of: view)) \(fields.joined(separator: " "))"
    }

    private func format(_ value: CGFloat) -> String {
        String(format: "%.1f", Double(value))
    }

    private func oneLine(_ text: String) -> String {
        let flattened = text
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return flattened.count > 200 ? String(flattened.prefix(200)) + "…" : flattened
    }
}
