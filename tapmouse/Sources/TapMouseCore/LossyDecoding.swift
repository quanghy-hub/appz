import Foundation

// MARK: - Báo cáo decode "khoan dung"

/// Báo cáo những gì đã bị **bỏ hoặc thay bằng default** khi decode config.
///
/// Decode config không được phép "mất tất cả" vì một giá trị lạ (enum raw value mới/không hợp lệ):
/// mỗi trường hỏng được thay bằng default đã ghi tài liệu, phần còn lại vẫn được giữ, và mọi
/// trường bị bỏ/thay đều được ghi vào đây để `ConfigStore` log + phơi ra cho UI/telemetry.
public struct ConfigLoadReport: Equatable, Sendable {
    public struct Warning: Equatable, Sendable, CustomStringConvertible {
        /// Đường dẫn tương đối trong config, ví dụ `trackpad.mappings[3]`.
        public var path: String
        /// Lý do bị bỏ/thay default.
        public var reason: String

        public init(path: String, reason: String) {
            self.path = path
            self.reason = reason
        }

        public var description: String {
            "\(path): \(reason)"
        }
    }

    public var warnings: [Warning]

    /// Version schema đọc được từ file khi nó cũ hơn `AppConfig.currentVersion` (config legacy /
    /// version 0). Khác `nil` nghĩa là config vừa được migrate lên version hiện tại.
    public var migratedFromVersion: Int?

    public init(warnings: [Warning] = [], migratedFromVersion: Int? = nil) {
        self.warnings = warnings
        self.migratedFromVersion = migratedFromVersion
    }

    /// Không có gì bị bỏ → config đọc được trọn vẹn.
    public var isClean: Bool {
        warnings.isEmpty
    }

    public var droppedCount: Int {
        warnings.count
    }

    public var summary: String {
        warnings.map(\.description).joined(separator: "; ")
    }
}

/// Thu thập cảnh báo trong lúc decode. Truyền qua `JSONDecoder.userInfo` để mọi struct lồng nhau
/// (kể cả phần tử trong mảng) ghi được vào cùng một báo cáo.
public final class ConfigDecodeRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [ConfigLoadReport.Warning] = []
    private var migratedFromVersion: Int?

    public init() {}

    public func record(path: String, reason: String) {
        lock.lock()
        storage.append(ConfigLoadReport.Warning(path: path, reason: reason))
        lock.unlock()
    }

    /// Ghi nhận config cũ (version thấp hơn hiện tại) đã được migrate.
    public func recordMigration(from version: Int) {
        lock.lock()
        migratedFromVersion = version
        lock.unlock()
    }

    public func record(path: String, error: Error) {
        record(path: path, reason: describeDecodingFailure(error))
    }

    public var report: ConfigLoadReport {
        lock.lock()
        defer { lock.unlock() }
        return ConfigLoadReport(warnings: storage, migratedFromVersion: migratedFromVersion)
    }
}

public extension CodingUserInfoKey {
    /// Key truyền `ConfigDecodeRecorder` vào `JSONDecoder.userInfo`.
    static var configLoadRecorder: CodingUserInfoKey {
        // rawValue là hằng chuỗi nên không bao giờ nil; tránh force-unwrap (rule force_unwrapping).
        guard let key = CodingUserInfoKey(rawValue: "TapMouse.configLoadRecorder") else {
            preconditionFailure("CodingUserInfoKey raw value must be valid")
        }
        return key
    }
}

enum ConfigDecodeContext {
    static func recorder(from decoder: Decoder) -> ConfigDecodeRecorder? {
        decoder.userInfo[.configLoadRecorder] as? ConfigDecodeRecorder
    }

    static func record(_ decoder: Decoder?, path: String, reason: String) {
        guard let decoder else { return }
        recorder(from: decoder)?.record(path: path, reason: reason)
    }

    static func recordMigration(_ decoder: Decoder, from version: Int) {
        recorder(from: decoder)?.recordMigration(from: version)
    }
}

func describeDecodingFailure(_ error: Error) -> String {
    guard let decodingError = error as? DecodingError else {
        return error.localizedDescription
    }
    switch decodingError {
    case let .dataCorrupted(context):
        return "invalid value (\(context.debugDescription))"
    case let .keyNotFound(key, context):
        return "missing key '\(key.stringValue)' (\(context.debugDescription))"
    case let .typeMismatch(type, context):
        return "expected \(type) (\(context.debugDescription))"
    case let .valueNotFound(type, context):
        return "missing \(type) value (\(context.debugDescription))"
    @unknown default:
        return "undecodable value"
    }
}

// MARK: - Decode khoan dung

extension KeyedDecodingContainer {
    /// Decode mảng "khoan dung": phần tử lỗi bị bỏ (và ghi vào `ConfigDecodeRecorder` nếu có),
    /// phần tử hợp lệ vẫn được giữ. Trả `nil` khi key không tồn tại hoặc không phải mảng.
    ///
    /// - Parameters:
    ///   - key: key của mảng.
    ///   - path: tiền tố đường dẫn cho báo cáo (mặc định = tên key).
    ///   - decoder: decoder gốc, dùng để lấy `ConfigDecodeRecorder` trong `userInfo`. Truyền `nil`
    ///     khi chỉ cần bỏ phần tử hỏng mà không cần báo cáo.
    func decodeLossyArray<Element: Decodable>(
        _: Element.Type,
        forKey key: Key,
        path: String? = nil,
        decoder: Decoder? = nil
    ) -> [Element]? {
        guard var container = try? nestedUnkeyedContainer(forKey: key) else {
            return nil
        }

        let label = path ?? key.stringValue
        let recorder = decoder.flatMap { ConfigDecodeContext.recorder(from: $0) }
        var elements: [Element] = []
        var index = 0

        while !container.isAtEnd {
            do {
                try elements.append(container.decode(Element.self))
            } catch {
                // Bỏ qua đúng một phần tử để phần còn lại của config vẫn sống.
                guard (try? container.decode(DiscardedJSONValue.self)) != nil else {
                    // Không skip được → dừng để không lặp vô hạn, báo phần tử hỏng cuối cùng.
                    recorder?.record(path: "\(label)[\(index)]", reason: describeDecodingFailure(error))
                    return elements
                }
                recorder?.record(path: "\(label)[\(index)]", reason: describeDecodingFailure(error))
            }
            index += 1
        }

        return elements
    }

    /// Decode một giá trị "khoan dung": giá trị lạ/không hợp lệ hoặc thiếu → `fallback`
    /// (default đã ghi tài liệu), phần còn lại của config vẫn được giữ.
    func decodeLossy<T: Decodable>(
        _ type: T.Type,
        forKey key: Key,
        from decoder: Decoder,
        fallback: @autoclosure () -> T
    ) -> T {
        let path = key.stringValue
        do {
            guard let value = try decodeIfPresent(type, forKey: key) else {
                return fallback()
            }
            return value
        } catch {
            ConfigDecodeContext.record(decoder, path: path, reason: describeDecodingFailure(error))
            return fallback()
        }
    }

    /// Decode một giá trị optional "khoan dung": giá trị lạ/không hợp lệ → `nil` kèm cảnh báo
    /// thay vì làm hỏng cả `AppConfig`.
    func decodeLossyOptional<T: Decodable>(
        _ type: T.Type,
        forKey key: Key,
        from decoder: Decoder
    ) -> T? {
        do {
            return try decodeIfPresent(type, forKey: key)
        } catch {
            ConfigDecodeContext.record(decoder, path: key.stringValue, reason: describeDecodingFailure(error))
            return nil
        }
    }
}

/// JSON value bất kỳ, dùng để "đốt" phần tử không decode được rồi đi tiếp.
private struct DiscardedJSONValue: Decodable {
    init(from decoder: Decoder) throws {
        if var array = try? decoder.unkeyedContainer() {
            while !array.isAtEnd {
                _ = try array.decode(DiscardedJSONValue.self)
            }
            return
        }

        if let object = try? decoder.container(keyedBy: AnyCodingKey.self) {
            for key in object.allKeys {
                _ = try object.decode(DiscardedJSONValue.self, forKey: key)
            }
            return
        }

        let singleValue = try decoder.singleValueContainer()
        if singleValue.decodeNil() {
            return
        }
        if (try? singleValue.decode(Bool.self)) != nil {
            return
        }
        if (try? singleValue.decode(Double.self)) != nil {
            return
        }
        if (try? singleValue.decode(String.self)) != nil {
            return
        }
    }
}

private struct AnyCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        intValue = nil
    }

    init?(intValue: Int) {
        stringValue = "\(intValue)"
        self.intValue = intValue
    }
}
