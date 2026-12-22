import Testing
import DeskhandCore

@Suite struct SwipeRecognizerTests {
    /// `count` fingers spread around the centroid (x, y).
    private func frame(_ count: Int, x: Double, y: Double = 0.5) -> [TouchPoint] {
        (0..<count).map { TouchPoint(x: x + Double($0) * 0.05 - 0.05, y: y) }
    }

    private func centroidFrame(_ count: Int, x: Double, y: Double = 0.5) -> [TouchPoint] {
        // Shift so the centroid is exactly (x, y).
        let points = frame(count, x: x, y: y)
        let mean = points.map(\.x).reduce(0, +) / Double(count)
        return points.map { TouchPoint(x: $0.x - mean + x, y: $0.y) }
    }

    @Test func threeFingersLeftFiresOnceAtThreshold() {
        var recognizer = SwipeRecognizer()
        #expect(recognizer.feed(touches: centroidFrame(3, x: 0.5), distance: 0.1) == nil)
        #expect(recognizer.feed(touches: centroidFrame(3, x: 0.45), distance: 0.1) == nil)
        #expect(recognizer.feed(touches: centroidFrame(3, x: 0.39), distance: 0.1)
            == SwipeGesture(fingers: 3, direction: .left))
        #expect(recognizer.feed(touches: centroidFrame(3, x: 0.30), distance: 0.1) == nil)
    }

    @Test func rightUpDownAndFourFingers() {
        func run(_ count: Int, to end: (Double, Double)) -> SwipeGesture? {
            var recognizer = SwipeRecognizer()
            _ = recognizer.feed(touches: centroidFrame(count, x: 0.5, y: 0.5), distance: 0.1)
            return recognizer.feed(touches: centroidFrame(count, x: end.0, y: end.1), distance: 0.1)
        }
        #expect(run(3, to: (0.62, 0.5)) == SwipeGesture(fingers: 3, direction: .right))
        #expect(run(4, to: (0.5, 0.65)) == SwipeGesture(fingers: 4, direction: .up))
        #expect(run(4, to: (0.5, 0.35)) == SwipeGesture(fingers: 4, direction: .down))
    }

    @Test func belowThresholdNoFire() {
        var recognizer = SwipeRecognizer()
        _ = recognizer.feed(touches: centroidFrame(3, x: 0.5), distance: 0.1)
        #expect(recognizer.feed(touches: centroidFrame(3, x: 0.42), distance: 0.1) == nil)
    }

    @Test func diagonalNotDominantNoFire() {
        var recognizer = SwipeRecognizer()
        _ = recognizer.feed(touches: centroidFrame(3, x: 0.5, y: 0.5), distance: 0.1)
        #expect(recognizer.feed(touches: centroidFrame(3, x: 0.62, y: 0.57), distance: 0.1) == nil)
    }

    @Test func twoAndFiveFingersIgnored() {
        for count in [2, 5] {
            var recognizer = SwipeRecognizer()
            _ = recognizer.feed(touches: centroidFrame(count, x: 0.5), distance: 0.1)
            #expect(recognizer.feed(touches: centroidFrame(count, x: 0.2), distance: 0.1) == nil)
        }
    }

    @Test func fingerCountChangeResets() {
        var recognizer = SwipeRecognizer()
        _ = recognizer.feed(touches: centroidFrame(3, x: 0.5), distance: 0.1)
        #expect(recognizer.feed(touches: centroidFrame(3, x: 0.42), distance: 0.1) == nil)
        #expect(recognizer.feed(touches: centroidFrame(4, x: 0.42), distance: 0.1) == nil)
        #expect(recognizer.feed(touches: centroidFrame(4, x: 0.34), distance: 0.1) == nil)
        #expect(recognizer.feed(touches: [], distance: 0.1) == nil)
        _ = recognizer.feed(touches: centroidFrame(4, x: 0.5), distance: 0.1)
        #expect(recognizer.feed(touches: centroidFrame(4, x: 0.39), distance: 0.1)
            == SwipeGesture(fingers: 4, direction: .left))
    }

    @Test func liftingOneFingerAfterASwipeDoesNotFireAgain() {
        var recognizer = SwipeRecognizer()
        _ = recognizer.feed(touches: centroidFrame(4, x: 0.5), distance: 0.1)
        #expect(recognizer.feed(touches: centroidFrame(4, x: 0.62), distance: 0.1) != nil)
        _ = recognizer.feed(touches: centroidFrame(3, x: 0.62), distance: 0.1)
        #expect(recognizer.feed(touches: centroidFrame(3, x: 0.80), distance: 0.1) == nil)
        _ = recognizer.feed(touches: [], distance: 0.1)
        _ = recognizer.feed(touches: centroidFrame(3, x: 0.5), distance: 0.1)
        #expect(recognizer.feed(touches: centroidFrame(3, x: 0.38), distance: 0.1)
            == SwipeGesture(fingers: 3, direction: .left))
    }

    @Test func liftResetsAllowsNextGesture() {
        var recognizer = SwipeRecognizer()
        _ = recognizer.feed(touches: centroidFrame(3, x: 0.5), distance: 0.1)
        #expect(recognizer.feed(touches: centroidFrame(3, x: 0.62), distance: 0.1) != nil)
        _ = recognizer.feed(touches: [], distance: 0.1)
        _ = recognizer.feed(touches: centroidFrame(3, x: 0.5), distance: 0.1)
        #expect(recognizer.feed(touches: centroidFrame(3, x: 0.62), distance: 0.1)
            == SwipeGesture(fingers: 3, direction: .right))
    }
}
