import AppKit
import AppzUI

/// Màn hình đích của overlay: hiện ở màn hình nơi user đang gõ, không phải màn hình cửa sổ Settings.
extension OverlayController {
    /// `visibleFrame` của màn hình đích, đã kẹp theo màn hình con trỏ khi không đọc được cửa sổ app khác.
    func targetVisibleFrame() -> NSRect {
        PanelFrameClamping.visibleFrame(for: targetScreen())
    }

    func targetScreen() -> NSScreen? {
        Self.focusedWindowScreen() ?? Self.screenUnderMouse()
    }

    static func screenUnderMouse() -> NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(location, $0.frame, false) }
    }

    /// Màn hình của cửa sổ đang focus ở app frontmost.
    /// `nil` khi app frontmost là chính TextZ (Settings đang mở) hoặc không đọc được danh sách cửa sổ.
    static func focusedWindowScreen() -> NSScreen? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let bounds = largestWindowBounds(pid: app.processIdentifier)
        else { return nil }
        return screen(overlappingCoreGraphics: bounds)
    }

    /// Cửa sổ lớp thường lớn nhất của app. Chỉ đọc hình học: không cần quyền Screen Recording.
    static func largestWindowBounds(pid: pid_t) -> CGRect? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        var best: CGRect?
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let dictionary = window[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
                  bounds.width > 1, bounds.height > 1
            else { continue }
            if bounds.width * bounds.height > (best.map { $0.width * $0.height } ?? 0) {
                best = bounds
            }
        }
        return best
    }

    /// Chọn màn hình chồng lấn nhiều nhất. `bounds` ở toạ độ CG (gốc trên-trái màn hình chính) nên phải đổi
    /// `NSScreen.frame` sang cùng hệ toạ độ trước khi so.
    static func screen(overlappingCoreGraphics bounds: CGRect) -> NSScreen? {
        guard let top = mainDisplayTop() else { return nil }
        var best: (screen: NSScreen, area: CGFloat)?
        for screen in NSScreen.screens {
            let frame = screen.frame
            let cgFrame = CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
            let overlap = cgFrame.intersection(bounds)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > (best?.area ?? 0) {
                best = (screen, area)
            }
        }
        return best?.screen
    }

    /// Mép trên của màn hình chính trong toạ độ NS (màn hình có gốc 0,0).
    static func mainDisplayTop() -> CGFloat? {
        NSScreen.screens.first { $0.frame.origin == .zero }?.frame.maxY ?? NSScreen.main?.frame.maxY
    }
}
