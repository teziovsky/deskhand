import Foundation

/// Order (as in LinearMouse): reverse, acceleration (scale), speed (add), modifier action.
public enum ScrollTransform {
    private static let modifierPriority: [ModifierKey] = [.option, .shift, .control, .command]

    public struct Result: Equatable, Sendable {
        public var delta: ScrollDelta
        /// The modifier whose action was performed. The caller removes its flag from the event
        /// (as LinearMouse does), so the app under the pointer does not apply its own ⌥/⇧ behaviour on top.
        /// An explicit `.none` action consumes nothing: the app keeps its native modifier behaviour.
        public var consumedModifier: ModifierKey?

        public init(delta: ScrollDelta, consumedModifier: ModifierKey? = nil) {
            self.delta = delta
            self.consumedModifier = consumedModifier
        }
    }

    public static func apply(_ delta: ScrollDelta, settings: ScrollSettings, modifiers: Set<ModifierKey>) -> ScrollDelta {
        transform(delta, settings: settings, modifiers: modifiers).delta
    }

    public static func transform(_ delta: ScrollDelta, settings: ScrollSettings, modifiers: Set<ModifierKey>) -> Result {
        var result = delta
        var vertical = Axis(line: delta.lineY, point: delta.pointY, fixed: delta.fixedY)
        var horizontal = Axis(line: delta.lineX, point: delta.pointX, fixed: delta.fixedX)

        vertical.transform(reverse: settings.reverseVertical ?? false,
                           acceleration: settings.acceleration.vertical, speed: settings.speed.vertical)
        horizontal.transform(reverse: settings.reverseHorizontal ?? false,
                             acceleration: settings.acceleration.horizontal, speed: settings.speed.horizontal)

        let selected = modifierPriority.lazy
            .filter(modifiers.contains)
            .compactMap { key in settings.modifiers[key].map { (key, $0) } }
            .first
        var consumed: ModifierKey?
        switch selected?.1 {
        case .changeSpeed(let multiplier):
            vertical.scale(by: multiplier)
            horizontal.scale(by: multiplier)
            consumed = selected?.0
        case .scrollHorizontally:
            swap(&vertical, &horizontal)
            consumed = selected?.0
        case .some(.none), nil:
            break
        }

        (result.lineY, result.pointY, result.fixedY) = (vertical.line, vertical.point, vertical.fixed)
        (result.lineX, result.pointX, result.fixedX) = (horizontal.line, horizontal.point, horizontal.fixed)
        return Result(delta: result, consumedModifier: consumed)
    }

    private struct Axis {
        var line: Int64
        var point: Double
        var fixed: Double

        var isZero: Bool { line == 0 && point == 0 && fixed == 0 }

        /// Sign of the first non-zero of point, fixed, line.
        var sign: Double {
            if point != 0 { return point < 0 ? -1 : 1 }
            if fixed != 0 { return fixed < 0 ? -1 : 1 }
            return line < 0 ? -1 : (line > 0 ? 1 : 0)
        }

        mutating func transform(reverse: Bool, acceleration: Double?, speed: Double?) {
            let hadInput = !isZero
            if reverse {
                line = -line
                point = -point
                fixed = -fixed
            }
            let sign = self.sign
            if let acceleration, acceleration != 1 {
                scale(by: acceleration)
            }
            if let speed, speed != 0, hadInput, sign != 0 {
                let target = point + sign * speed
                point = target
                fixed = target / 10
                line = Int64(sign) * max(1, Self.whole(abs(target) / 10))
            }
        }

        /// A whole number of lines. `Int64(_:)` traps on a value out of range or not finite, and this runs in
        /// the event tap for every scroll event: whatever the settings or the event hold, it must not.
        static func whole(_ value: Double) -> Int64 {
            guard value.isFinite else { return 0 }
            return Int64(min(max(value, -1e15), 1e15))
        }

        /// LinearMouse parity (`ScrollWheelEventView.transform`): lines round to nearest (halves away
        /// from zero) with magnitude at least 1 for non-zero lines.
        mutating func scale(by factor: Double) {
            let scaledLine = Double(line) * factor
            if scaledLine == 0 {
                line = 0
            } else {
                let magnitude = max(abs(scaledLine).rounded(.toNearestOrAwayFromZero), 1)
                line = Self.whole(scaledLine < 0 ? -magnitude : magnitude)
            }
            point *= factor
            fixed *= factor
        }
    }
}
