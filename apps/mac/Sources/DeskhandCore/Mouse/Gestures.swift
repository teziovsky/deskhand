import Foundation

/// A trackpad swipe: 3 or 4 fingers in one of four directions. JSON key: `"3-left"`.
public struct SwipeGesture: Hashable, Codable, CodingKeyRepresentable, Sendable {
    public enum Direction: String, CaseIterable, Codable, Sendable {
        case left, right, up, down
    }

    public static let fingerCounts = [3, 4]

    public var fingers: Int
    public var direction: Direction

    public init(fingers: Int, direction: Direction) {
        self.fingers = fingers
        self.direction = direction
    }

    /// Every gesture, three-finger ones first, in the order the settings page lists them.
    public static let all: [SwipeGesture] = fingerCounts.flatMap { fingers in
        Direction.allCases.map { SwipeGesture(fingers: fingers, direction: $0) }
    }

    public var key: String { "\(fingers)-\(direction.rawValue)" }

    public init?(key: String) {
        let parts = key.split(separator: "-")
        guard parts.count == 2, let fingers = Int(parts[0]), Self.fingerCounts.contains(fingers),
              let direction = Direction(rawValue: String(parts[1])) else { return nil }
        self.init(fingers: fingers, direction: direction)
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public var codingKey: CodingKey { Key(stringValue: key) }

    public init?<T: CodingKey>(codingKey: T) {
        self.init(key: codingKey.stringValue)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let key = try container.decode(String.self)
        guard let gesture = SwipeGesture(key: key) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown gesture '\(key)'")
        }
        self = gesture
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(key)
    }
}

/// What a swipe does. JSON: `"system"`, `{"shell":{"command":…}}`, `{"shortcut":<KeyCombo>}`,
/// `{"switcher":{"shortcut":"<uuid>"}}`.
public enum GestureAction: Codable, Equatable, Sendable {
    /// macOS handles the swipe (stored explicitly only to override an inherited action).
    case system
    case shell(command: String)
    case shortcut(KeyCombo)
    case switcher(shortcutID: UUID)

    private enum CodingKeys: String, CodingKey { case shell, shortcut, switcher }
    private enum ShellKeys: String, CodingKey { case command }
    private enum SwitcherKeys: String, CodingKey { case shortcut }

    public init(from decoder: Decoder) throws {
        if let keyed = try? decoder.container(keyedBy: CodingKeys.self) {
            if keyed.contains(.shell) {
                let inner = try keyed.nestedContainer(keyedBy: ShellKeys.self, forKey: .shell)
                self = .shell(command: try inner.decode(String.self, forKey: .command))
                return
            }
            if keyed.contains(.shortcut) {
                self = .shortcut(try keyed.decode(KeyCombo.self, forKey: .shortcut))
                return
            }
            if keyed.contains(.switcher) {
                let inner = try keyed.nestedContainer(keyedBy: SwitcherKeys.self, forKey: .switcher)
                self = .switcher(shortcutID: try inner.decode(UUID.self, forKey: .shortcut))
                return
            }
        }
        let single = try decoder.singleValueContainer()
        let value = try single.decode(String.self)
        guard value == "system" else {
            throw DecodingError.dataCorruptedError(in: single, debugDescription: "Unknown gesture action '\(value)'")
        }
        self = .system
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .system:
            var single = encoder.singleValueContainer()
            try single.encode("system")
        case .shell(let command):
            var keyed = encoder.container(keyedBy: CodingKeys.self)
            var inner = keyed.nestedContainer(keyedBy: ShellKeys.self, forKey: .shell)
            try inner.encode(command, forKey: .command)
        case .shortcut(let combo):
            var keyed = encoder.container(keyedBy: CodingKeys.self)
            try keyed.encode(combo, forKey: .shortcut)
        case .switcher(let id):
            var keyed = encoder.container(keyedBy: CodingKeys.self)
            var inner = keyed.nestedContainer(keyedBy: SwitcherKeys.self, forKey: .switcher)
            try inner.encode(id, forKey: .shortcut)
        }
    }
}
