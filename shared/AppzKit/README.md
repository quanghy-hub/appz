# AppzKit

Thư viện Swift Package dùng chung (`shared engine`) cho hệ sinh thái các ứng dụng macOS: **TapMouse**, **Monitor-Z**, và **Translat-Z**.

## Các Module

### 1. `AppzHotKey` (Mới)
Engine quản lý phím tắt toàn cục và ghi nhận tổ hợp phím với **quyền ưu tiên tối thượng (Highest Priority Event Tap)**:
- **`AppzHighPriorityEventTap`**: Bắt chặn sự kiện phím ở mức thấp nhất hệ thống (`.cghidEventTap` tại `.headInsertEventTap`), đảm bảo **chặn hoàn toàn (swallow / return `nil`)** mọi kích hoạt phím khác (Spotlight Cmd+Space, Mission Control, phím tắt của ứng dụng khác, phím Media) khi người dùng đang trong chế độ gán phím. Hỗ trợ dự phòng thông minh qua `.cgSessionEventTap` và Local Event Monitor.
- **`AppzShortcut`**: Cấu trúc Codable, Sendable đại diện cho phím tắt với định dạng ký hiệu chuẩn macOS (⌘, ⌥, ⌃, ⇧, fn), lưu trữ văn bản và phân giải tên phím.
- **`AppzShortcutRecorder`**: Reactive ViewModel quản lý tiến trình gán phím, hỗ trợ phím Esc để hủy và Delete để xóa.
- **`AppzGlobalHotKeyManager`**: Đăng ký HotKey toàn cục tiết kiệm pin dựa trên Carbon Event Manager (`RegisterEventHotKey`).
- **`AppzShortcutRecorderField` & `AppzShortcutRecorderWindowController`**: Giao diện SwiftUI inline và modal HUD chuyên nghiệp để gán phím.

### 2. `AppzPermissions`
Engine quản lý và xin cấp quyền hệ thống macOS (Accessibility, Screen Recording, Input Monitoring, Automation).
- **`PermissionCoordinator`**: Quản lý reactive trạng thái quyền, tự động lắng nghe khi app active hoặc polling chu kỳ.
- **`AppzPermissionView`**: Giao diện cấp quyền chuẩn macOS SwiftUI với hiệu ứng gradient bo tròn, card trạng thái và nút deep link System Settings.
- **`AppzPermissionWarningBanner`**: Banner cảnh báo quyền chưa cấp có thể đặt ngay đầu màn hình Settings hoặc Dropdown menu.
- **`AppzPermissionWindowController`**: Quản lý cửa sổ cấp quyền dạng floating panel singleton (`.show(coordinator:)`).

### 3. `AppzUI`
Thành phần giao diện và tiện ích hiển thị cửa sổ macOS:
- **`AppzFloatingPanel`**: Lớp NSPanel chuẩn hóa cho Menu Bar Utility Apps (`.nonactivatingPanel`, không chiếm focus, bo góc liquid, tự động click-ra-ngoài để đóng và tự căn lề mép màn hình).
- **`AppzAboutView`**: Màn hình About đồng bộ cho hệ sinh thái các app indie macOS.
- **`MacVisualEffectView`**: SwiftUI wrapper cho `NSVisualEffectView` (blur, HUD window, glass).
- **`PanelFrameClamping`**: Căn lề vị trí cửa sổ thông minh theo con trỏ chuột hoặc màn hình chính, chống tràn viền.
- **`PanelOutsideClickDismissalMonitor`**: Tự động lắng nghe sự kiện click ra ngoài để đóng floating panel/popover.
- **`CustomSegmentedPicker`**: Segmented picker phong cách hiện đại với animation spring.
- **`CapsuleSlider`**: Slider dạng capsule tương tác mượt mà, hỗ trợ accessibility và kéo trượt thời gian thực.
- **`AppzSettingsCard` & `AppzSettingsRow`**: Bộ khung dựng UI Settings phong cách macOS Sequoia / Tahoe.

### 4. `AppzFoundation`
Các tiện ích nền tảng macOS:
- **`LaunchAtLoginManager`**: Quản lý tự khởi động cùng hệ điều hành qua `SMAppService.mainApp` (macOS 13+).
- **`AppLogger`**: Chuẩn hóa hệ thống `Logger` (OSLog) theo category và subsystem chuẩn Apple.
- **`SystemSettingsURLs`**: URL deep-link đến các mục Privacy & Security trong System Settings.

## Hướng dẫn Tích hợp vào Dự án

### SPM (`Package.swift`):
```swift
dependencies: [
    .package(path: "../shared/AppzKit")
],
targets: [
    .target(
        name: "MyApp",
        dependencies: [
            .product(name: "AppzHotKey", package: "AppzKit"),
            .product(name: "AppzPermissions", package: "AppzKit"),
            .product(name: "AppzUI", package: "AppzKit"),
            .product(name: "AppzFoundation", package: "AppzKit"),
        ]
    )
]
```

### Xcode Project (`.xcodeproj`):
Kéo thư mục `shared/AppzKit` vào Xcode Project Navigator dưới dạng Local Package Dependency hoặc link vào target thông qua Package Dependencies.
