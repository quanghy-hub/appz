import Foundation

/// Bundled fallback phrasebook for offline demo (en→vi). Mirrors chromez phrase coverage for common words.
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
        "yesterday": "hôm qua",
    ]

    static func translate(_ text: String) -> String? {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let direct = enToVi[key] {
            return direct
        }
        // word-by-word fallback
        let words = key.split(separator: " ").map(String.init)
        if words.count > 1 {
            var translatedWords: [String] = []
            var hit = false
            for w in words {
                if let t = enToVi[w] {
                    translatedWords.append(t); hit = true
                } else {
                    translatedWords.append(w)
                }
            }
            if hit {
                return translatedWords.joined(separator: " ")
            }
        }
        return nil
    }
}
