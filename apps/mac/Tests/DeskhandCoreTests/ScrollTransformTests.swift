import XCTest
@testable import DeskhandCore

final class ScrollTransformTests: XCTestCase {
    private func settings(_ device: DeviceIdentity) -> ScrollSettings {
        ProfileResolver.resolve(for: device, profiles: SampleMouse.settings.profiles).scroll
    }

    private let lift = DeviceIdentity(category: .mouse, vendorID: 0x046D, productID: 0xB031, serialNumber: "SERIAL01",
        name: "Lift")
    private let receiver = DeviceIdentity(category: .mouse, vendorID: 0x046D, productID: 0xC548, name: "Receiver")
    private let trackpad = DeviceIdentity(category: .trackpad, vendorID: 0, productID: 0, name: "Trackpad")

    private let notch = ScrollDelta(lineY: -1, pointY: -1, fixedY: -0.1)

    func testOneWheelNotchBecomes15PointsReversed() {
        let out = ScrollTransform.apply(notch, settings: settings(lift), modifiers: [])
        XCTAssertEqual(out.pointY, 15)
        XCTAssertEqual(out.fixedY, 1.5, accuracy: 1e-9)
        XCTAssertEqual(out.lineY, 1)
    }

    func testOptionMultipliesBy2_5() {
        let out = ScrollTransform.apply(notch, settings: settings(lift), modifiers: [.option])
        XCTAssertEqual(out.pointY, 37.5)
        XCTAssertEqual(out.lineY, 3)
    }

    func testReceiverDefaultsLeaveShiftToMacOS() {
        let input = ScrollDelta(lineY: -1, pointY: -1, fixedY: -0.1)
        let result = ScrollTransform.transform(input, settings: settings(receiver), modifiers: [.shift])
        XCTAssertNil(result.consumedModifier)
        XCTAssertEqual(result.delta, ScrollTransform.apply(input, settings: settings(receiver), modifiers: []))
    }

    func testScrollHorizontallySwapsAxesAndConsumesModifier() {
        let swap = ScrollSettings(modifiers: [.shift: .scrollHorizontally])
        let input = ScrollDelta(lineY: -1, lineX: 2, pointY: -3, pointX: 4, fixedY: -0.3, fixedX: 0.4)
        let result = ScrollTransform.transform(input, settings: swap, modifiers: [.shift])
        XCTAssertEqual(result.consumedModifier, .shift)
        XCTAssertEqual(result.delta.lineX, -1)
        XCTAssertEqual(result.delta.lineY, 2)
        XCTAssertEqual(result.delta.pointX, -3)
        XCTAssertEqual(result.delta.pointY, 4)
        XCTAssertEqual(result.delta.fixedX, -0.3)
        XCTAssertEqual(result.delta.fixedY, 0.4)
    }

    func testChangeSpeedConsumesModifierAndNoneDoesNot() {
        let config = ScrollSettings(modifiers: [.option: .changeSpeed(multiplier: 2), .control: ModifierAction.none])
        XCTAssertEqual(ScrollTransform.transform(notch, settings: config, modifiers: [.option,
            .command]).consumedModifier,
                       .option)
        XCTAssertNil(ScrollTransform.transform(notch, settings: config, modifiers: [.control]).consumedModifier)
        XCTAssertNil(ScrollTransform.transform(notch, settings: config, modifiers: [.command]).consumedModifier)
    }

    func testContinuousTrackpadEventUsesOnlyTrackpadScaling() {
        let input = ScrollDelta(pointY: -4, isContinuous: true)
        let out = ScrollTransform.apply(input, settings: settings(trackpad), modifiers: [])
        XCTAssertEqual(out.pointY, -6)
        XCTAssertTrue(out.isContinuous)
    }

    func testMomentumEventPassesThroughScalingOnly() {
        let input = ScrollDelta(pointY: -2, fixedY: -2, isContinuous: true, hasMomentum: true)
        let out = ScrollTransform.apply(input, settings: settings(trackpad), modifiers: [])
        XCTAssertEqual(out.pointY, -3)
        XCTAssertEqual(out.fixedY, -3)
        XCTAssertEqual(out.lineY, 0)
        XCTAssertTrue(out.hasMomentum)
    }

    func testZeroDeltaIsUnchanged() {
        for device in [lift, receiver, trackpad] {
            for mods: Set<ModifierKey> in [[], [.option], [.shift]] {
                let zero = ScrollDelta()
                XCTAssertEqual(ScrollTransform.apply(zero, settings: settings(device), modifiers: mods), zero)
            }
        }
    }

    func testModifierPriorityOptionBeforeShift() {
        let config = ScrollSettings(modifiers: [.option: .changeSpeed(multiplier: 3), .shift: .scrollHorizontally])
        let result = ScrollTransform.transform(ScrollDelta(lineY: -1, lineX: 1), settings: config, modifiers: [.shift,
            .option])
        XCTAssertEqual(result.delta.lineY, -3)
        XCTAssertEqual(result.delta.lineX, 3)
        XCTAssertEqual(result.consumedModifier, .option)
    }

    func testAccelerationRoundsLinesToNearestWithMinimumOne() {
        // LinearMouse parity: round half away from zero, magnitude at least 1 for non-zero lines.
        let trackpad = ScrollTransform.apply(ScrollDelta(lineY: 1), settings: settings(trackpad), modifiers: [])
        XCTAssertEqual(trackpad.lineY, 2, "x1.5: 1 line -> 2")
        let slight = ScrollSettings(acceleration: Axes(vertical: 1.2))
        XCTAssertEqual(ScrollTransform.apply(ScrollDelta(lineY: 1), settings: slight, modifiers: []).lineY, 1,
                       "x1.2: 1 line -> 1 (nearest), not 2 (ceiling)")
        let small = ScrollSettings(acceleration: Axes(vertical: 0.2))
        XCTAssertEqual(ScrollTransform.apply(ScrollDelta(lineY: -2), settings: small, modifiers: []).lineY, -1)
    }

    func testChangeSpeedRoundsLinesToNearest() {
        let config = ScrollSettings(modifiers: [.option: .changeSpeed(multiplier: 1.2)])
        XCTAssertEqual(ScrollTransform.apply(ScrollDelta(lineY: 1), settings: config, modifiers: [.option]).lineY, 1)
    }

    func testChangeSpeedKeepsZeroLinesZero() {
        let settings = ScrollSettings(modifiers: [.option: .changeSpeed(multiplier: 2)])
        let out = ScrollTransform.apply(ScrollDelta(pointY: 3), settings: settings, modifiers: [.option])
        XCTAssertEqual(out.lineY, 0)
        XCTAssertEqual(out.pointY, 6)
    }

    func testChangeSpeedBelowOneKeepsMinimumMagnitudeOfOneLine() {
        let settings = ScrollSettings(modifiers: [.option: .changeSpeed(multiplier: 0.1)])
        let out = ScrollTransform.apply(ScrollDelta(lineY: -1, lineX: 2), settings: settings, modifiers: [.option])
        XCTAssertEqual(out.lineY, -1)
        XCTAssertEqual(out.lineX, 1)
    }

    func testSpeedAppliesToHorizontalAxisIndependentlyAndOnlyWithInput() {
        let settings = ScrollSettings(
            reverseHorizontal: true, acceleration: Axes(horizontal: 0), speed: Axes(vertical: 15, horizontal: 20))
        let out = ScrollTransform.apply(ScrollDelta(lineX: 1, pointX: 1), settings: settings, modifiers: [])
        XCTAssertEqual(out.pointX, -20)
        XCTAssertEqual(out.lineX, -2)
        XCTAssertEqual(out.pointY, 0)
        XCTAssertEqual(out.lineY, 0)
    }
}
