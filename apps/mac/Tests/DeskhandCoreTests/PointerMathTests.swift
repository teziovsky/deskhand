import XCTest
@testable import DeskhandCore

final class PointerMathTests: XCTestCase {
    func testSpeed045MapsToResolution() {
        XCTAssertEqual(PointerMath.resolution(forSpeed: 0.45), 85.41, accuracy: 0.01)
    }

    func testSpeedBoundsAreClamped() {
        XCTAssertEqual(PointerMath.resolution(forSpeed: 0), 1200, accuracy: 0.0001)
        XCTAssertEqual(PointerMath.resolution(forSpeed: 1), 40, accuracy: 0.0001)
    }
}
