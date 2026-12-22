import CoreGraphics
import DeskhandCore
import XCTest
@testable import DeskhandApp

@MainActor
final class ScrollEventTapTests: XCTestCase {
    private func makeTap(setEnabled: ((Bool) -> Void)? = nil) -> ScrollEventTap {
        ScrollEventTap(router: DeviceRouter(), settings: { SampleMouse.settings }, setEnabled: setEnabled)
    }

    private func wheelNotchDown() throws -> CGEvent {
        try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: -1, wheel2: 0, wheel3: 0))
    }

    func testTapReenablesAfterDisableEvent() throws {
        var calls: [Bool] = []
        let tap = makeTap { calls.append($0) }
        let event = try wheelNotchDown()

        XCTAssertTrue(tap.handle(type: .tapDisabledByTimeout, event: event) === event)
        XCTAssertTrue(tap.handle(type: .tapDisabledByUserInput, event: event) === event)

        XCTAssertEqual(calls, [true, true])
    }

    func testSyntheticEventsPassUntouched() throws {
        let tap = makeTap()
        let event = try wheelNotchDown()
        event.setIntegerValueField(.eventSourceUserData, value: ScrollEventAdapter.syntheticMarker)
        let before = ScrollEventAdapter.read(event)

        XCTAssertTrue(tap.handle(type: .scrollWheel, event: event) === event)

        XCTAssertEqual(ScrollEventAdapter.read(event), before)
    }

    func testScrollEventIsTransformedWithResolvedProfile() throws {
        let tap = makeTap()
        let event = try wheelNotchDown()

        XCTAssertTrue(tap.handle(type: .scrollWheel, event: event) === event)

        // "Any mouse" default: reversed, 15 points per notch.
        let after = ScrollEventAdapter.read(event)
        XCTAssertEqual(after.lineY, 1)
        XCTAssertEqual(after.pointY, 15)
    }

    func testOptionModifierAppliesProfileAction() throws {
        let tap = makeTap()
        let event = try wheelNotchDown()
        event.flags = .maskAlternate

        _ = tap.handle(type: .scrollWheel, event: event)

        // Option = changeSpeed x2.5 on top of reverse + 15 points (37.5 pt; CGEvent stores whole points,
        // the fixed-point delta keeps the fraction).
        let after = ScrollEventAdapter.read(event)
        XCTAssertEqual(after.pointY, 37)
        XCTAssertEqual(after.fixedY, 3.75, accuracy: 1e-3)
    }

    func testHandledModifierFlagIsRemovedAndOthersStay() throws {
        let tap = makeTap()
        let event = try wheelNotchDown()
        event.flags = [.maskAlternate, .maskCommand]

        _ = tap.handle(type: .scrollWheel, event: event)

        XCTAssertFalse(event.flags.contains(.maskAlternate), "⌥ ran changeSpeed, so the app must not see it")
        XCTAssertTrue(event.flags.contains(.maskCommand), "⌘ has no action and stays")
    }

    func testModifierWithoutActionStays() throws {
        let tap = makeTap()
        let event = try wheelNotchDown()
        event.flags = .maskShift

        _ = tap.handle(type: .scrollWheel, event: event)

        XCTAssertTrue(event.flags.contains(.maskShift), "no ⇧ action by default: macOS's native Shift+wheel applies")
    }
}
