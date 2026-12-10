import Foundation

/// Pure JSON-frame walking for Gemini Live server frames (no transport, no I/O).
public enum GeminiFrameParsing {
    /// Tìm `{ "<name>": { "text": "..." } }` ở bất kỳ độ sâu nào.
    public static func findTranscriptionText(named name: String, in object: Any) -> String? {
        guard let dictionary = object as? [String: Any] else {
            if let array = object as? [Any] {
                for value in array {
                    if let found = findTranscriptionText(named: name, in: value) {
                        return found
                    }
                }
            }
            return nil
        }
        if let node = dictionary[name] as? [String: Any], let text = node["text"] as? String {
            return text
        }
        for value in dictionary.values {
            if let found = findTranscriptionText(named: name, in: value) {
                return found
            }
        }
        return nil
    }

    public static func findValue(forKey key: String, in object: Any) -> Any? {
        if let dictionary = object as? [String: Any] {
            // `setupComplete` là object rỗng: trả dictionary rỗng thay vì nil.
            if let value = dictionary[key] {
                return value
            }
            for value in dictionary.values {
                if let found = findValue(forKey: key, in: value) {
                    return found
                }
            }
        }
        if let array = object as? [Any] {
            for value in array {
                if let found = findValue(forKey: key, in: value) {
                    return found
                }
            }
        }
        return nil
    }
}
