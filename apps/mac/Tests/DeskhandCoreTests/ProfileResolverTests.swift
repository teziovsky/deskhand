import XCTest
@testable import DeskhandCore

final class ProfileResolverTests: XCTestCase {
    private let profiles = SampleMouse.settings.profiles

    private func resolve(_ device: DeviceIdentity) -> ResolvedMouseSettings {
        ProfileResolver.resolve(for: device, profiles: profiles)
    }

    func testLiftInheritsOptionMultiplierFromAnyMouse() {
        let lift = DeviceIdentity(category: .mouse, vendorID: 0x046D, productID: 0xB031, serialNumber: "SERIAL01",
            name: "LIFT")
        let result = resolve(lift)
        XCTAssertEqual(result.pointer.disableAcceleration, true)
        XCTAssertNil(result.pointer.speed)
        XCTAssertEqual(result.scroll.reverseVertical, true)
        XCTAssertEqual(result.scroll.speed.vertical, 15)
        XCTAssertEqual(result.scroll.acceleration.vertical, 0)
        XCTAssertEqual(result.scroll.modifiers, [.option: .changeSpeed(multiplier: 2.5)])
    }

    func testUsbReceiverGetsItsSpeedAndNoShiftAction() {
        let receiver = DeviceIdentity(category: .mouse, vendorID: 0x046D, productID: 0xC548, name: "USB Receiver")
        let result = resolve(receiver)
        XCTAssertEqual(result.pointer.speed, 0.45)
        XCTAssertNil(result.scroll.modifiers[.shift])
        XCTAssertEqual(result.scroll.modifiers[.option], .changeSpeed(multiplier: 2.5))
    }

    func testUnknownMouseGetsAnyMouseProfile() {
        let unknown = DeviceIdentity(category: .mouse, vendorID: 0x1234, productID: 0x5678, name: "Unknown")
        let any = profiles[0]
        XCTAssertEqual(resolve(unknown), ResolvedMouseSettings(pointer: any.pointer, scroll: any.scroll))
    }

    func testTrackpadIgnoresMouseProfiles() {
        let trackpad = DeviceIdentity(category: .trackpad, vendorID: 0, productID: 0, name: "Trackpad")
        let result = resolve(trackpad)
        XCTAssertNil(result.scroll.reverseVertical)
        XCTAssertEqual(result.scroll.acceleration, Axes(vertical: 1.5, horizontal: 1))
        XCTAssertEqual(result.scroll.speed, Axes(vertical: nil, horizontal: nil))
        XCTAssertTrue(result.scroll.modifiers.isEmpty)
    }

    func testDifferentSerialDoesNotMatchLiftProfile() {
        let other = DeviceIdentity(category: .mouse, vendorID: 0x046D, productID: 0xB031, serialNumber: "OTHER",
            name: "LIFT")
        let any = profiles[0]
        XCTAssertEqual(resolve(other), ResolvedMouseSettings(pointer: any.pointer, scroll: any.scroll))
    }

    func testLaterProfileOverridesPerAxisAndPerModifierKey() {
        let device = DeviceIdentity(category: .mouse, vendorID: 1, productID: 2, name: "X")
        let base = MouseProfile(name: "a", match: DeviceMatch(category: .mouse),
            scroll: ScrollSettings(speed: Axes(vertical: 10, horizontal: 5),
                                   modifiers: [.option: .changeSpeed(multiplier: 2), .shift: .none]))
        let over = MouseProfile(name: "b", match: DeviceMatch(category: .mouse),
            scroll: ScrollSettings(speed: Axes(vertical: 20),
                                   modifiers: [.option: .scrollHorizontally]))
        let result = ProfileResolver.resolve(for: device, profiles: [base, over])
        XCTAssertEqual(result.scroll.speed, Axes(vertical: 20, horizontal: 5))
        XCTAssertEqual(result.scroll.modifiers, [.option: .scrollHorizontally, .shift: ModifierAction.none])
    }

    func testInheritedResolvesOnlyEarlierProfilesCoveringThisOne() {
        let lift = profiles[3]
        let inherited = ProfileResolver.inherited(before: lift.id, in: profiles)
        // Any mouse covers the Lift; the USB Receiver (other product) does not.
        XCTAssertEqual(inherited.sources.map(\.name), ["Any mouse"])
        XCTAssertEqual(inherited.settings.scroll.modifiers, [.option: .changeSpeed(multiplier: 2.5)])
        XCTAssertNil(inherited.settings.pointer.speed)

        let any = ProfileResolver.inherited(before: profiles[0].id, in: profiles)
        XCTAssertTrue(any.sources.isEmpty)
        XCTAssertEqual(any.settings, ResolvedMouseSettings())

        let trackpad = ProfileResolver.inherited(before: profiles[2].id, in: profiles)
        XCTAssertTrue(trackpad.sources.isEmpty, "mouse profiles never cover the trackpad")
    }

    func testInheritedSkipsSpecificProfilesForGenericOne() {
        let specific = MouseProfile(name: "s", match: DeviceMatch(category: .mouse, vendorID: 1, productID: 2),
                                    pointer: PointerSettings(speed: 0.3))
        let generic = MouseProfile(name: "g", match: DeviceMatch(category: .mouse))
        let inherited = ProfileResolver.inherited(before: generic.id, in: [specific, generic])
        XCTAssertTrue(inherited.sources.isEmpty)
    }
}
