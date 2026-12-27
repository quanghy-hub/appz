import AppKit
import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// ScreenCaptureKit still-image capture with a custom selection overlay.
///
/// `SCScreenshotManager` has no interactive selection UI (unlike the
/// `screencapture -i` CLI), so we capture the full display first, show that
/// frozen backdrop in a borderless overlay (`sharingType = .none`, so the
/// overlay itself never appears in captures), and let the user drag a region
/// or click a window. Cropping happens on the captured `CGImage` using the
/// real pixel scale derived from the returned image size.
@MainActor
enum ScreenCaptureKitCapture {
    enum Outcome {
        case image(CGImage)
        case cancelled
        case failed
    }

    static func capture(windowMode: Bool) async -> Outcome {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            return .failed
        }

        guard let display = display(for: content) else { return .failed }
        // Ghép NSScreen theo displayID (SCDisplay.width/height là pixel,
        // frame của NSScreen là point — so sánh kích thước sẽ trượt trên Retina).
        guard let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == display.displayID
        }) ?? NSScreen.main else { return .failed }
        let scale = screen.backingScaleFactor

        let backdrop: CGImage
        do {
            let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int(CGFloat(display.width) * scale)
            config.height = Int(CGFloat(display.height) * scale)
            config.showsCursor = false
            backdrop = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            return .failed
        }

        let primaryHeight = NSScreen.screens.map(\.frame.maxY).max() ?? screen.frame.maxY
        let selection = await ScreenCaptureSelectionOverlay.present(
            backdrop: backdrop,
            screenFrame: screen.frame,
            windowMode: windowMode,
            windows: content.windows,
            primaryHeight: primaryHeight
        )

        switch selection {
        case .cancelled:
            return .cancelled
        case let .region(rect):
            guard let cropped = crop(
                image: backdrop,
                selectionPoints: rect,
                displayFrame: screen.frame
            ) else {
                return .failed
            }
            return .image(cropped)
        case let .windowPick(point):
            return await captureWindow(
                at: point,
                content: content,
                backdrop: backdrop,
                screenFrame: screen.frame,
                scale: scale
            )
        }
    }

    static func display(for content: SCShareableContent) -> SCDisplay? {
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }),
           let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
           let display = content.displays.first(where: { $0.displayID == number })
        {
            return display
        }
        return content.displays.first
    }

    private static func captureWindow(
        at point: CGPoint,
        content: SCShareableContent,
        backdrop: CGImage,
        screenFrame _: CGRect,
        scale: CGFloat
    ) async -> Outcome {
        guard let window = window(at: point, in: content) else {
            // Click hit no window (desktop): fall back to the full display.
            return .image(backdrop)
        }
        do {
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let config = SCStreamConfiguration()
            config.width = max(1, Int(window.frame.width * scale))
            config.height = max(1, Int(window.frame.height * scale))
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return .image(image)
        } catch {
            DebugLog.write("captureWindow failed: \(error.localizedDescription)")
            return .failed
        }
    }

    /// Windows containing `probe`, smallest area first (pure helper).
    static func containingWindows(at probe: CGPoint, in windows: [SCWindow]) -> [SCWindow] {
        windows.filter { $0.frame.contains(probe) }
            .sorted { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// Convert an SCWindow frame (top-left origin, global) to overlay-local
    /// AppKit points (bottom-left origin, relative to `screenFrame`).
    static func highlightRect(
        forWindowFrame frame: CGRect,
        screenFrame: CGRect,
        primaryHeight: CGFloat
    ) -> CGRect {
        let appKitY = primaryHeight - frame.maxY
        return CGRect(
            x: frame.minX - screenFrame.minX,
            y: appKitY - screenFrame.minY,
            width: frame.width,
            height: frame.height
        )
    }

    /// Smallest on-screen window containing `point` (by area).
    /// `point` is in AppKit coordinates (bottom-left origin); `SCWindow.frame`
    /// is in top-left-origin screen coordinates, so the point is flipped first.
    /// Own-app windows stay eligible: the selection overlay is created after
    /// the shareable content is fetched, so it cannot appear in this list.
    static func window(at point: CGPoint, in content: SCShareableContent) -> SCWindow? {
        let primaryHeight = NSScreen.screens.map(\.frame.maxY).max() ?? point.y
        let flipped = CGPoint(x: point.x, y: primaryHeight - point.y)
        return containingWindows(at: flipped, in: content.windows).first
    }

    /// Crop `image` to `selectionPoints` (AppKit points, bottom-left origin,
    /// relative to `displayFrame`). Pixel scale is derived from the actual
    /// image size, so Retina and non-Retina displays both crop correctly.
    static func crop(image: CGImage, selectionPoints: CGRect, displayFrame: CGRect) -> CGImage? {
        let pixelRect = pixelRect(
            forSelectionPoints: selectionPoints,
            displayFrame: displayFrame,
            imageSize: CGSize(width: image.width, height: image.height)
        )
        guard pixelRect.width >= 1, pixelRect.height >= 1,
              let cropped = image.cropping(to: pixelRect.integral)
        else {
            return nil
        }
        return cropped
    }

    static func pixelRect(
        forSelectionPoints rect: CGRect,
        displayFrame: CGRect,
        imageSize: CGSize
    ) -> CGRect {
        guard displayFrame.width > 0, displayFrame.height > 0 else { return .zero }
        let scaleX = imageSize.width / displayFrame.width
        let scaleY = imageSize.height / displayFrame.height
        let relative = CGRect(
            x: rect.minX - displayFrame.minX,
            y: rect.minY - displayFrame.minY,
            width: rect.width,
            height: rect.height
        )
        // Image coordinates are top-left origin; AppKit points are bottom-left.
        let pixelY = imageSize.height - (relative.minY + relative.height) * scaleY
        let raw = CGRect(
            x: relative.minX * scaleX,
            y: pixelY,
            width: relative.width * scaleX,
            height: relative.height * scaleY
        )
        let clamped = raw.intersection(CGRect(origin: .zero, size: imageSize))
        return clamped.isNull ? .zero : clamped
    }

    static func pngData(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

/// Borderless full-display overlay that dims a frozen backdrop capture and
/// collects a drag region (or a click for window picking).
@MainActor
final class ScreenCaptureSelectionOverlay: NSObject {
    enum Selection {
        case region(CGRect)
        case windowPick(CGPoint)
        case cancelled
    }

    private static let clickThreshold: CGFloat = 4

    private let screenFrame: CGRect
    private let windowMode: Bool
    private var window: NSWindow?
    private var view: SelectionView?
    private var cancelMonitor: ScreenCaptureRightClickCancelMonitor?
    private var continuation: CheckedContinuation<Selection, Never>?
    private var finished = false

    private init(screenFrame: CGRect, windowMode: Bool) {
        self.screenFrame = screenFrame
        self.windowMode = windowMode
    }

    static func present(
        backdrop: CGImage,
        screenFrame: CGRect,
        windowMode: Bool,
        windows: [SCWindow],
        primaryHeight: CGFloat
    ) async -> Selection {
        let overlay = ScreenCaptureSelectionOverlay(screenFrame: screenFrame, windowMode: windowMode)
        return await overlay.run(backdrop: backdrop, windows: windows, primaryHeight: primaryHeight)
    }

    private func run(backdrop: CGImage, windows: [SCWindow], primaryHeight: CGFloat) async -> Selection {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            let view = SelectionView(frame: screenFrame)
            view.backdrop = backdrop
            let panel = NSWindow(
                contentRect: screenFrame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            panel.contentView = view
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
            panel.sharingType = .none
            panel.ignoresMouseEvents = false
            self.window = panel
            self.view = view

            view.onDragChanged = { [weak self] rect in self?.view?.selectionRect = rect }
            view.onMouseUp = { [weak self] start, end in self?.handleMouseUp(start: start, end: end) }
            view.onCancelKey = { [weak self] in self?.finish(.cancelled) }
            view.windowMode = windowMode
            if windowMode {
                panel.acceptsMouseMovedEvents = true
                let frame = screenFrame
                view.hoverWindowProvider = { [windows, frame] localPoint in
                    let global = CGPoint(
                        x: localPoint.x + frame.minX,
                        y: localPoint.y + frame.minY
                    )
                    let flipped = CGPoint(x: global.x, y: primaryHeight - global.y)
                    guard let hit = ScreenCaptureKitCapture.containingWindows(at: flipped, in: windows).first else {
                        return nil
                    }
                    return ScreenCaptureKitCapture.highlightRect(
                        forWindowFrame: hit.frame,
                        screenFrame: frame,
                        primaryHeight: primaryHeight
                    )
                }
            }

            let monitor = ScreenCaptureRightClickCancelMonitor { [weak self] in
                Task { @MainActor [weak self] in self?.finish(.cancelled) }
            }
            cancelMonitor = monitor
            monitor.start()

            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(view)
            panel.invalidateCursorRects(for: view)
        }
    }

    private func handleMouseUp(start: CGPoint, end: CGPoint) {
        let distance = hypot(end.x - start.x, end.y - start.y)
        if distance < Self.clickThreshold {
            // Click = pick the window under the cursor (window mode parity).
            finish(.windowPick(screenFrame.origin.offsetBy(end)))
        } else {
            let rect = CGRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            finish(.region(screenFrame.origin.offsetBy(rect)))
        }
    }

    private func finish(_ selection: Selection) {
        guard !finished else { return }
        finished = true
        cancelMonitor?.stop()
        cancelMonitor = nil
        window?.orderOut(nil)
        window = nil
        view = nil
        continuation?.resume(returning: selection)
        continuation = nil
    }
}

private extension CGPoint {
    func offsetBy(_ point: CGPoint) -> CGPoint {
        CGPoint(x: x + point.x, y: y + point.y)
    }

    func offsetBy(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + x, y: rect.minY + y, width: rect.width, height: rect.height)
    }
}

/// Dims the backdrop and draws the in-progress selection rectangle.
@MainActor
private final class SelectionView: NSView {
    var backdrop: CGImage? {
        didSet { needsDisplay = true }
    }

    var selectionRect: CGRect? {
        didSet { needsDisplay = true }
    }

    /// Window mode: the window under the cursor is highlighted live.
    var windowMode = false
    var hoverWindowFrame: CGRect? {
        didSet { needsDisplay = true }
    }

    var hoverWindowProvider: ((CGPoint) -> CGRect?)?

    var onDragChanged: ((CGRect?) -> Void)?
    var onMouseUp: ((CGPoint, CGPoint) -> Void)?
    var onCancelKey: (() -> Void)?

    private var dragStart: CGPoint?

    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if let backdrop {
            context.draw(backdrop, in: bounds)
        }
        context.setFillColor(NSColor.black.withAlphaComponent(0.35).cgColor)
        if let selectionRect {
            let path = CGMutablePath()
            path.addRect(bounds)
            path.addRect(selectionRect)
            context.addPath(path)
            context.clip(using: .evenOdd)
            context.fillPath(using: .evenOdd)
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(2)
            context.stroke(selectionRect)
        } else {
            context.fill(bounds)
            if let hoverWindowFrame {
                context.setFillColor(NSColor.white.withAlphaComponent(0.10).cgColor)
                context.fill(hoverWindowFrame)
                context.setStrokeColor(NSColor.systemBlue.cgColor)
                context.setLineWidth(3)
                context.stroke(hoverWindowFrame)
            }
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        discardCursorRects()
        if !windowMode {
            addCursorRect(bounds, cursor: .crosshair)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard windowMode, dragStart == nil else { return }
        let local = convert(event.locationInWindow, from: nil)
        hoverWindowFrame = hoverWindowProvider?(local)
    }

    override func mouseDown(with event: NSEvent) {
        dragStart = convert(event.locationInWindow, from: nil)
        selectionRect = nil
        hoverWindowFrame = nil
        onDragChanged?(nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        let current = convert(event.locationInWindow, from: nil)
        let rect = CGRect(
            x: min(dragStart.x, current.x),
            y: min(dragStart.y, current.y),
            width: abs(current.x - dragStart.x),
            height: abs(current.y - dragStart.y)
        )
        selectionRect = rect
        onDragChanged?(rect)
    }

    override func mouseUp(with event: NSEvent) {
        guard let dragStart else { return }
        let end = convert(event.locationInWindow, from: nil)
        self.dragStart = nil
        onMouseUp?(dragStart, end)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onCancelKey?()
        } else {
            super.keyDown(with: event)
        }
    }

    override func rightMouseDown(with _: NSEvent) {
        onCancelKey?()
    }
}
