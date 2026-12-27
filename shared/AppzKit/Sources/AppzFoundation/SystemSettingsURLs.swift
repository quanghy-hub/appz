import Foundation
#if canImport(AppKit)
    import AppKit
#endif

public enum SystemSettingsURLs {
    /// Chuỗi cấu hình không hợp lệ thì rơi về trang Hỗ trợ Apple thay vì crash (không force unwrap).
    public static let accessibility = makeURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    public static let inputMonitoring = makeURL("x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
    public static let screenCapture = makeURL("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    public static let automation = makeURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
    public static let microphone = makeURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    public static let speechRecognition = makeURL("x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
    public static let keyboard = makeURL("x-apple.systempreferences:com.apple.Keyboard-Settings.extension")

    /// Đích dự phòng khi URL System Settings không tạo được. Không force unwrap.
    public static var supportURL: URL {
        URLComponents(string: "https://support.apple.com")?.url ?? URL(fileURLWithPath: "/")
    }

    /// Tạo URL an toàn từ chuỗi cấu hình; chuỗi hỏng hoặc thiếu scheme trả về `supportURL`.
    static func makeURL(_ string: String) -> URL {
        guard let url = URL(string: string), url.scheme != nil else { return supportURL }
        return url
    }

    @MainActor
    public static func open(_ url: URL) {
        #if canImport(AppKit)
            NSWorkspace.shared.open(url)
        #endif
    }
}
