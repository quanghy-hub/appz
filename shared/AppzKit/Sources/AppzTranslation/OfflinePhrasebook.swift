import Foundation

/// Bundled exact-match phrasebook for offline translation (en↔vi).
enum OfflinePhrasebook {
    static let enToVi: [String: String] = [
        "hello": "xin chào",
        "hello world": "xin chào thế giới",
        "world": "thế giới",
        "good morning": "chào buổi sáng",
        "good night": "chúc ngủ ngon",
        "thank you": "cảm ơn",
        "thanks": "cảm ơn",
        "please": "làm ơn",
        "yes": "vâng",
        "no": "không",
        "love": "yêu",
        "friend": "bạn bè",
        "family": "gia đình",
        "water": "nước",
        "food": "thức ăn",
        "house": "ngôi nhà",
        "time": "thời gian",
        "day": "ngày",
        "night": "đêm",
        "man": "người đàn ông",
        "woman": "người phụ nữ",
        "child": "đứa trẻ",
        "book": "quyển sách",
        "computer": "máy tính",
        "language": "ngôn ngữ",
        "translation": "bản dịch",
        "offline": "ngoại tuyến",
        "online": "trực tuyến",
        "translate": "dịch",
        "clipboard": "bảng tạm",
        "screen": "màn hình",
        "capture": "chụp",
        "settings": "cài đặt",
        "hello, how are you?": "xin chào, bạn khỏe không?",
        "how are you": "bạn khỏe không",
        "i love you": "tôi yêu bạn",
        "goodbye": "tạm biệt",
        "see you later": "hẹn gặp lại",
        "what is your name?": "bạn tên là gì?",
        "my name is": "tên tôi là",
        "where are you from?": "bạn đến từ đâu?",
        "i am from vietnam": "tôi đến từ việt nam",
        "help": "giúp đỡ",
        "sorry": "xin lỗi",
        "excuse me": "xin lỗi",
        "welcome": "chào mừng",
        "today": "hôm nay",
        "tomorrow": "ngày mai",
        "yesterday": "hôm qua"
    ]

    static func normalize(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while let last = s.last, last.isPunctuation || last.isWhitespace {
            s.removeLast()
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let normalizedEnToVi: [String: String] = {
        var dict: [String: String] = [:]
        for (k, v) in enToVi {
            dict[normalize(k)] = v
        }
        return dict
    }()

    private static let normalizedViToEn: [String: String] = {
        var dict: [String: String] = [:]
        for (k, v) in enToVi {
            let normVi = normalize(v)
            if dict[normVi] == nil {
                dict[normVi] = normalize(k)
            }
        }
        return dict
    }()

    static func isPairSupported(source: Language, target: Language) -> Bool {
        (source == .english && target == .vietnamese) || (source == .vietnamese && target == .english)
    }

    static func translate(_ text: String, from: Language = .english, to: Language = .vietnamese) -> String? {
        let key = normalize(text)
        guard !key.isEmpty else { return nil }

        if from == .english, to == .vietnamese {
            return normalizedEnToVi[key]
        } else if from == .vietnamese, to == .english {
            return normalizedViToEn[key]
        }
        return nil
    }
}
