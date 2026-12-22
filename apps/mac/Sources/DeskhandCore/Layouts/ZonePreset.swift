import Foundation

extension Zone {
    /// A zone as fractions 0…1 of the display's visible area, from its top-left corner.
    public struct UnitRect: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public var zone: Zone { Zone.frame(x: x, y: y, width: width, height: height).canonical }

        /// Kept on the display and at least `minimum` in each direction; the size gives way to the position.
        public func clamped(minimum: Double = 0.05) -> UnitRect {
            let x = min(max(self.x, 0), 1 - minimum)
            let y = min(max(self.y, 0), 1 - minimum)
            return UnitRect(
                x: x, y: y, width: min(max(width, minimum), 1 - x), height: min(max(height, minimum), 1 - y))
        }
    }

    /// Where the zone is on the display; nil for `.keep` (the window keeps its own frame).
    public var unitRect: UnitRect? {
        switch self {
        case .keep: nil
        case .full: UnitRect(x: 0, y: 0, width: 1, height: 1)
        case .left: UnitRect(x: 0, y: 0, width: 0.5, height: 1)
        case .right: UnitRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case let .frame(x, y, width, height): UnitRect(x: x, y: y, width: width, height: height)
        }
    }

    /// The same place on the display (to a thousandth), however it is written.
    public func isSamePlace(as other: Zone) -> Bool {
        guard let mine = unitRect, let theirs = other.unitRect else { return self == other }
        return [mine.x - theirs.x, mine.y - theirs.y, mine.width - theirs.width, mine.height - theirs.height]
            .allSatisfy { abs($0) < 0.001 }
    }

    /// A frame that is the whole display or one of its halves, by its name.
    public var canonical: Zone {
        guard case .frame = self else { return self }
        return [Zone.full, .left, .right].first(where: isSamePlace) ?? self
    }
}

/// The ready-made places of the layout map's palette.
public enum ZonePreset: String, CaseIterable, Sendable {
    case full, leftHalf, rightHalf, leftThird, centerThird, rightThird, leftTwoThirds, rightTwoThirds
    case topLeft, topRight, bottomLeft, bottomRight, center, topHalf, bottomHalf

    public var zone: Zone {
        let third = 1.0 / 3
        func frame(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Zone {
            .frame(x: x, y: y, width: width, height: height)
        }
        return switch self {
        case .full: .full
        case .leftHalf: .left
        case .rightHalf: .right
        case .leftThird: frame(0, 0, third, 1)
        case .centerThird: frame(third, 0, third, 1)
        case .rightThird: frame(2 * third, 0, third, 1)
        case .leftTwoThirds: frame(0, 0, 2 * third, 1)
        case .rightTwoThirds: frame(third, 0, 2 * third, 1)
        case .topLeft: frame(0, 0, 0.5, 0.5)
        case .topRight: frame(0.5, 0, 0.5, 0.5)
        case .bottomLeft: frame(0, 0.5, 0.5, 0.5)
        case .bottomRight: frame(0.5, 0.5, 0.5, 0.5)
        case .center: frame(0.15, 0.1, 0.7, 0.8)
        case .topHalf: frame(0, 0, 1, 0.5)
        case .bottomHalf: frame(0, 0.5, 1, 0.5)
        }
    }

    /// The preset a zone is, if it is one.
    public static func matching(_ zone: Zone) -> ZonePreset? {
        allCases.first { $0.zone.isSamePlace(as: zone) }
    }
}
