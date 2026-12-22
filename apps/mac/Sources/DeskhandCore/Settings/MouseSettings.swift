import Foundation

public enum DeviceCategory: String, Codable, Equatable, Sendable {
    case mouse, trackpad
}

public struct Axes<T: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    public var vertical: T?
    public var horizontal: T?

    public init(vertical: T? = nil, horizontal: T? = nil) {
        self.vertical = vertical
        self.horizontal = horizontal
    }
}

public enum ModifierKey: String, Codable, Equatable, Hashable, CaseIterable, CodingKeyRepresentable, Sendable {
    case option, shift, control, command
}

/// JSON shapes: `"scrollHorizontally"`, `"none"`, `{"changeSpeed": {"multiplier": 2.5}}`.
public enum ModifierAction: Codable, Equatable, Sendable {
    case changeSpeed(multiplier: Double)
    case scrollHorizontally
    case none

    public static let multiplierRange: ClosedRange<Double> = 0.1...10

    private enum CodingKeys: String, CodingKey { case changeSpeed }
    private enum ChangeSpeedKeys: String, CodingKey { case multiplier }

    public init(from decoder: Decoder) throws {
        if let keyed = try? decoder.container(keyedBy: CodingKeys.self), keyed.contains(.changeSpeed) {
            let inner = try keyed.nestedContainer(keyedBy: ChangeSpeedKeys.self, forKey: .changeSpeed)
            self = .changeSpeed(multiplier: try inner.decode(Double.self, forKey: .multiplier))
            return
        }
        let single = try decoder.singleValueContainer()
        switch try single.decode(String.self) {
        case "scrollHorizontally": self = .scrollHorizontally
        case "none": self = .none
        case let other:
            throw DecodingError.dataCorruptedError(in: single, debugDescription: "Unknown modifier action '\(other)'")
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .changeSpeed(let multiplier):
            var keyed = encoder.container(keyedBy: CodingKeys.self)
            var inner = keyed.nestedContainer(keyedBy: ChangeSpeedKeys.self, forKey: .changeSpeed)
            try inner.encode(multiplier, forKey: .multiplier)
        case .scrollHorizontally:
            var single = encoder.singleValueContainer()
            try single.encode("scrollHorizontally")
        case .none:
            var single = encoder.singleValueContainer()
            try single.encode("none")
        }
    }

    func normalized() -> ModifierAction {
        guard case .changeSpeed(let multiplier) = self else { return self }
        let clamped = min(max(multiplier, Self.multiplierRange.lowerBound), Self.multiplierRange.upperBound)
        return .changeSpeed(multiplier: clamped)
    }
}

public struct DeviceMatch: Codable, Equatable, Sendable {
    public var category: DeviceCategory
    public var vendorID: Int?
    public var productID: Int?
    public var serialNumber: String?

    public init(category: DeviceCategory, vendorID: Int? = nil, productID: Int? = nil, serialNumber: String? = nil) {
        self.category = category
        self.vendorID = vendorID
        self.productID = productID
        self.serialNumber = serialNumber
    }
}

public struct PointerSettings: Codable, Equatable, Sendable {
    public static let speedRange: ClosedRange<Double> = 0...1

    public var disableAcceleration: Bool?
    /// 0...1, nil = system.
    public var speed: Double?

    public init(disableAcceleration: Bool? = nil, speed: Double? = nil) {
        self.disableAcceleration = disableAcceleration
        self.speed = speed
    }

    func normalized() -> PointerSettings {
        var copy = self
        copy.speed = speed.map { min(max($0, Self.speedRange.lowerBound), Self.speedRange.upperBound) }
        return copy
    }
}

public struct ScrollSettings: Codable, Equatable, Sendable {
    public static let speedRange: ClosedRange<Double> = 0...200
    /// The page only writes 0, 1 and 1.5; a hand-edited file may hold more, within reason.
    public static let accelerationRange: ClosedRange<Double> = 0...100

    public var reverseVertical: Bool?
    public var reverseHorizontal: Bool?
    public var acceleration: Axes<Double>
    public var speed: Axes<Double>
    public var modifiers: [ModifierKey: ModifierAction]

    public init(
        reverseVertical: Bool? = nil,
        reverseHorizontal: Bool? = nil,
        acceleration: Axes<Double> = Axes(),
        speed: Axes<Double> = Axes(),
        modifiers: [ModifierKey: ModifierAction] = [:]
    ) {
        self.reverseVertical = reverseVertical
        self.reverseHorizontal = reverseHorizontal
        self.acceleration = acceleration
        self.speed = speed
        self.modifiers = modifiers
    }

    private enum CodingKeys: String, CodingKey {
        case reverseVertical, reverseHorizontal, acceleration, speed, modifiers
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        reverseVertical = container.lenient(Bool.self, forKey: .reverseVertical)
        reverseHorizontal = container.lenient(Bool.self, forKey: .reverseHorizontal)
        acceleration = container.lenient(Axes<Double>.self, forKey: .acceleration) ?? Axes()
        speed = container.lenient(Axes<Double>.self, forKey: .speed) ?? Axes()
        modifiers = container.lenientDictionary([ModifierKey: ModifierAction].self, forKey: .modifiers) ?? [:]
    }

    func normalized() -> ScrollSettings {
        var copy = self
        let clamp = { (value: Double) in min(max(value, Self.speedRange.lowerBound), Self.speedRange.upperBound) }
        copy.speed = Axes(vertical: speed.vertical.map(clamp), horizontal: speed.horizontal.map(clamp))
        let limit = { (value: Double) in
            min(max(value, Self.accelerationRange.lowerBound), Self.accelerationRange.upperBound)
        }
        copy.acceleration = Axes(
            vertical: acceleration.vertical.map(limit), horizontal: acceleration.horizontal.map(limit))
        copy.modifiers = modifiers.mapValues { $0.normalized() }
        return copy
    }
}

public struct MouseProfile: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var match: DeviceMatch
    public var pointer: PointerSettings
    public var scroll: ScrollSettings
    /// Trackpad profiles only: swipes with an action (missing = macOS).
    public var gestures: [SwipeGesture: GestureAction] = [:]
    /// How far fingers travel before a swipe counts, as a fraction of the trackpad's width; nil = inherited.
    public var swipeDistance: Double?

    public static let swipeDistanceRange: ClosedRange<Double> = 0.05...0.30
    public static let defaultSwipeDistance = 0.10

    public init(
        id: UUID = UUID(),
        name: String,
        match: DeviceMatch,
        pointer: PointerSettings = PointerSettings(),
        scroll: ScrollSettings = ScrollSettings()
    ) {
        self.id = id
        self.name = name
        self.match = match
        self.pointer = pointer
        self.scroll = scroll
    }

    private enum CodingKeys: String, CodingKey { case id, name, match, pointer, scroll, gestures, swipeDistance }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.lenient(UUID.self, forKey: .id) ?? UUID()
        name = container.lenient(String.self, forKey: .name) ?? ""
        // A match that is there but invalid drops the profile: read as "any mouse" it would take over every mouse.
        match = container.contains(.match)
            ? try container.decode(DeviceMatch.self, forKey: .match) : DeviceMatch(category: .mouse)
        pointer = container.lenient(PointerSettings.self, forKey: .pointer) ?? PointerSettings()
        scroll = container.lenient(ScrollSettings.self, forKey: .scroll) ?? ScrollSettings()
        gestures = container.lenientDictionary([SwipeGesture: GestureAction].self, forKey: .gestures) ?? [:]
        swipeDistance = container.lenient(Double.self, forKey: .swipeDistance)
    }

    func normalized() -> MouseProfile {
        var copy = self
        copy.pointer = pointer.normalized()
        copy.scroll = scroll.normalized()
        copy.swipeDistance = swipeDistance.map {
            min(max($0, Self.swipeDistanceRange.lowerBound), Self.swipeDistanceRange.upperBound)
        }
        return copy
    }
}

public struct MouseSettings: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var profiles: [MouseProfile]

    public init(enabled: Bool = true, profiles: [MouseProfile]) {
        self.enabled = enabled
        self.profiles = profiles
    }

    private enum CodingKeys: String, CodingKey { case enabled, profiles }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = container.lenient(Bool.self, forKey: .enabled) ?? true
        profiles = container.lenientArray(MouseProfile.self, forKey: .profiles) ?? Self.defaults.profiles
    }

    /// One profile for every mouse that changes nothing yet: devices keep their macOS settings until it is edited.
    public static let defaults = MouseSettings(profiles: [
        MouseProfile(
            id: UUID(uuidString: "5B1A0001-0000-4000-8000-000000000001")!,
            name: "Any mouse",
            match: DeviceMatch(category: .mouse))
    ])
}
