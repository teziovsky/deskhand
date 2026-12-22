import Foundation

/// Settings are read value by value: one that does not decode (a hand edit, a value written by another
/// version of the app) falls back to its default, and a list or dictionary loses only that entry, instead
/// of the whole file counting as corrupt. `collect` tells which values those were.
enum LenientDecoding {
    /// Filled by one decode on one thread.
    final class Collector: @unchecked Sendable {
        var paths: [String] = []
    }

    @TaskLocal static var collector: Collector?

    /// Runs a decode and returns its value with the paths of the values that were replaced or dropped,
    /// e.g. `mouse.profiles[1].match`.
    static func collect<T>(_ decode: () throws -> T) rethrows -> (value: T, invalid: [String]) {
        let collector = Collector()
        let value = try $collector.withValue(collector, operation: decode)
        return (value, collector.paths)
    }

    static func record(_ path: [CodingKey]) {
        let text = path.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
        collector?.paths.append(text.replacingOccurrences(of: ".[", with: "["))
    }

    struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }

        init(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) { nil }
    }

    /// An element of a list or dictionary: nil instead of an error when it does not decode.
    struct Lossy<T: Decodable>: Decodable {
        let value: T?

        init(from decoder: Decoder) {
            do {
                value = try T(from: decoder)
            } catch {
                value = nil
                LenientDecoding.record(decoder.codingPath)
            }
        }
    }
}

extension KeyedDecodingContainer {
    /// The value; nil when the key is missing, null or holds something that does not decode.
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        do {
            return try decodeIfPresent(type, forKey: key)
        } catch {
            LenientDecoding.record(codingPath + [key])
            return nil
        }
    }

    /// The list without the elements that do not decode; nil when the key is missing or not a list.
    func lenientArray<T: Decodable>(_ type: T.Type, forKey key: Key) -> [T]? {
        lenient([LenientDecoding.Lossy<T>].self, forKey: key)?.compactMap(\.value)
    }

    /// The dictionary without the entries whose key or value does not decode.
    func lenientDictionary<Name: CodingKeyRepresentable & Hashable, Value: Decodable>(
        _ type: [Name: Value].Type, forKey key: Key
    ) -> [Name: Value]? {
        guard let raw = lenient([String: LenientDecoding.Lossy<Value>].self, forKey: key) else { return nil }
        var result: [Name: Value] = [:]
        for (text, entry) in raw {
            guard let value = entry.value else { continue }
            let entryKey = LenientDecoding.Key(stringValue: text)
            guard let name = Name(codingKey: entryKey) else {
                LenientDecoding.record(codingPath + [key, entryKey])
                continue
            }
            result[name] = value
        }
        return result
    }
}
