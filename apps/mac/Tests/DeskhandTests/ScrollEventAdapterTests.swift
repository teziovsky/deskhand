import CoreGraphics
import DeskhandCore
import XCTest
@testable import DeskhandApp

@MainActor
final class ScrollEventAdapterTests: XCTestCase {
    func testAdapterRoundTrip() throws {
        let event = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: -1, wheel2: 0, wheel3: 0))
        var delta = ScrollEventAdapter.read(event)
        XCTAssertEqual(delta.lineY, -1)
        XCTAssertFalse(delta.isContinuous)

        delta.pointY = 15
        delta.lineY = 1
        ScrollEventAdapter.write(delta, to: event)

        XCTAssertEqual(ScrollEventAdapter.read(event), delta)
    }
}
