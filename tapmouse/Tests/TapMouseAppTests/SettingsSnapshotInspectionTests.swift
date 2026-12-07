import AppKit
import SwiftUI
import TapMouseCore
import XCTest

/// Renders every settings section offscreen into an `NSWindow` and inspects the AppKit view tree
/// as text. No screen capture or Accessibility permission is involved: the window is never shown
/// on screen, and the dump only reads the local view hierarchy.
///
/// PNG snapshots are written for humans to `SNAPSHOT_DIR` when set, otherwise to
/// `NSTemporaryDirectory()/tapmouse-snapshots`.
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

    private let sections: [SectionCase] = [
        SectionCase(section: .mouse, slug: "mouse", header: "Mouse"),
        SectionCase(section: .trackpad, slug: "trackpad", header: "Trackpad"),
        SectionCase(section: .edge, slug: "edge", header: "Edge Zones"),
        SectionCase(section: .tuning, slug: "tuning", header: "Tuning"),
        SectionCase(section: .about, slug: "about", header: "About")
    ]

    private let renderSizes: [RenderSize] = [
        RenderSize(size: CGSize(width: 900, height: 700), slug: "900x700"),
        RenderSize(size: CGSize(width: 1100, height: 800), slug: "1100x800")
    ]

    func testSettingsSectionsRenderIntoInspectedViewTree() throws {
        defer { PermissionManager.shared.stopMonitoring() }
        let snapshotDirectory = try makeSnapshotDirectory()
        let viewModel = SettingsViewModel(
            config: AppConfig(),
            actionRunner: ActionRunner(scheduler: ManualScheduler())
        ) { _ in }

        for section in sections {
            for renderSize in renderSizes {
                let result = try render(
                    section: section,
                    size: renderSize,
                    viewModel: viewModel,
                    snapshotDirectory: snapshotDirectory
                )

                XCTAssertFalse(result.dump.isEmpty, "\(section.slug)-\(renderSize.slug): empty view-tree dump")
                if section.section == .mouse {
                    XCTAssertTrue(
                        result.dump.contains(section.header),
                        "\(section.slug)-\(renderSize.slug): dump must contain the section header \(section.header)"
                    )
                }
                XCTAssertTrue(
                    FileManager.default.fileExists(atPath: result.pngURL.path),
                    "\(section.slug)-\(renderSize.slug): PNG snapshot missing"
                )
                let pngSize = try FileManager.default.attributesOfItem(atPath: result.pngURL.path)[.size] as? Int ?? 0
                XCTAssertGreaterThan(pngSize, 1024, "\(section.slug)-\(renderSize.slug): PNG snapshot must be > 1 KB")
            }
        }
    }

    // MARK: - Rendering

    private struct RenderResult {
        let dump: String
        let pngURL: URL
    }

    private func render(
        section: SectionCase,
        size: RenderSize,
        viewModel: SettingsViewModel,
        snapshotDirectory: URL
    ) throws -> RenderResult {
        viewModel.selectedSection = section.section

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

        let dump = dumpViewTree(hostingView)
        let pngURL = snapshotDirectory.appendingPathComponent("\(section.slug)-\(size.slug).png")
        let textURL = snapshotDirectory.appendingPathComponent("\(section.slug)-\(size.slug).txt")

        guard let bitmap = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) else {
            XCTFail("\(section.slug)-\(size.slug): could not create bitmap rep")
            return RenderResult(dump: dump, pngURL: pngURL)
        }
        hostingView.cacheDisplay(in: hostingView.bounds, to: bitmap)
        guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
            XCTFail("\(section.slug)-\(size.slug): could not encode PNG")
            return RenderResult(dump: dump, pngURL: pngURL)
        }
        try pngData.write(to: pngURL)
        try dump.write(to: textURL, atomically: true, encoding: .utf8)

        return RenderResult(dump: dump, pngURL: pngURL)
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
