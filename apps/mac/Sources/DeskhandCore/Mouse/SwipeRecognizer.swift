/// One finger on the trackpad, normalized to 0…1 with y growing upwards (as `NSTouch.normalizedPosition`).
public struct TouchPoint: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Turns trackpad frames into at most one swipe per gesture.
/// A gesture is exactly 3 or 4 fingers; any change in the finger count starts it over from where the fingers
/// are (fingers land one by one, so the count passes through 1, 2, 3 at the start of a swipe).
public struct SwipeRecognizer: Sendable {
    private var fingers = 0
    private var start: TouchPoint?
    private var fired = false

    public init() {}

    /// - Parameters:
    ///   - touches: the fingers touching now (not ended or cancelled).
    ///   - distance: how far the centroid travels before the swipe counts, as a fraction of the trackpad.
    public mutating func feed(touches: [TouchPoint], distance: Double) -> SwipeGesture? {
        guard SwipeGesture.fingerCounts.contains(touches.count) else {
            // Below three fingers the gesture is over; five or more never counts.
            reset(fingers: touches.count)
            if touches.count < SwipeGesture.fingerCounts[0] { fired = false }
            return nil
        }
        // 3 ↔ 4 fingers starts over from here, but a swipe that already fired stays fired until the fingers lift.
        if touches.count != fingers {
            let alreadyFired = fired
            reset(fingers: touches.count)
            fired = alreadyFired
        }
        let centre = Self.centroid(touches)
        guard let start else {
            self.start = centre
            return nil
        }
        guard !fired else { return nil }
        let dx = centre.x - start.x
        let dy = centre.y - start.y
        let direction: SwipeGesture.Direction
        if abs(dx) >= distance, abs(dx) > 2 * abs(dy) {
            direction = dx < 0 ? .left : .right
        } else if abs(dy) >= distance, abs(dy) > 2 * abs(dx) {
            direction = dy > 0 ? .up : .down
        } else {
            return nil
        }
        fired = true
        return SwipeGesture(fingers: touches.count, direction: direction)
    }

    private mutating func reset(fingers: Int) {
        self.fingers = fingers
        start = nil
        fired = false
    }

    private static func centroid(_ touches: [TouchPoint]) -> TouchPoint {
        let count = Double(touches.count)
        return TouchPoint(
            x: touches.map(\.x).reduce(0, +) / count,
            y: touches.map(\.y).reduce(0, +) / count)
    }
}
