import Foundation

public struct MediaAction: ActionExecutable {
    public let definition: ActionDefinition
    private let mediaKeyCode: Int32

    public init(
        id: String,
        name: String,
        detail: String,
        mediaKeyCode: Int32
    ) {
        definition = ActionDefinition(
            id: id,
            name: name,
            category: .media,
            kind: .systemControl,
            defaultShortcut: nil,
            detail: detail,
            requiresAccessibility: true
        )
        self.mediaKeyCode = mediaKeyCode
    }

    public func execute(with context: ActionContext) -> Bool {
        context.postMediaKey(mediaKeyCode)
        return true
    }
}

public let defaultMediaActions: [any ActionExecutable] = [
    MediaAction(id: "media_play_pause", name: "Play / Pause", detail: "Play or pause media playback.", mediaKeyCode: 16),
    MediaAction(id: "media_next", name: "Next Track", detail: "Skip to the next media track.", mediaKeyCode: 17),
    MediaAction(id: "media_prev", name: "Previous Track", detail: "Skip to the previous media track.", mediaKeyCode: 18),
    MediaAction(id: "media_volume_up", name: "Volume Up", detail: "Increase the system volume.", mediaKeyCode: 0),
    MediaAction(id: "media_volume_down", name: "Volume Down", detail: "Decrease the system volume.", mediaKeyCode: 1),
    MediaAction(id: "media_mute", name: "Mute", detail: "Mute or unmute the system volume.", mediaKeyCode: 7),
    MediaAction(id: "media_brightness_up", name: "Brightness Up", detail: "Increase screen brightness.", mediaKeyCode: 2),
    MediaAction(id: "media_brightness_down", name: "Brightness Down", detail: "Decrease screen brightness.", mediaKeyCode: 3),
    MediaAction(id: "media_illum_up", name: "Keyboard Brightness Up", detail: "Increase keyboard backlight brightness.", mediaKeyCode: 21),
    MediaAction(id: "media_illum_down", name: "Keyboard Brightness Down", detail: "Decrease keyboard backlight brightness.", mediaKeyCode: 20)
]
