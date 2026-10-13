import Foundation

struct LossyDecodableArray<Element: Decodable>: Decodable {
    var elements: [Element]

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var elements: [Element] = []

        while !container.isAtEnd {
            do {
                try elements.append(container.decode(Element.self))
            } catch {
                _ = try container.decode(DiscardedJSONValue.self)
            }
        }

        self.elements = elements
    }
}

extension KeyedDecodingContainer {
    func decodeLossyArray<Element: Decodable>(
        _: Element.Type,
        forKey key: Key
    ) -> [Element]? {
        try? decodeIfPresent(LossyDecodableArray<Element>.self, forKey: key)?.elements
    }
}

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
