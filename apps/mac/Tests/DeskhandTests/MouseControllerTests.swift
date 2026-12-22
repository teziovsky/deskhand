import XCTest
import DeskhandCore
@testable import DeskhandApp

private final class FakePointerTarget: PointerTarget {
    var original: (acceleration: Double?, resolution: Double?, linearScaling: Int?) { (nil, nil, nil) }
    var resolutions: [Double] = []
    var linearScaling: [Bool] = []
    func setLinearScaling(_ enabled: Bool) -> Bool { linearScaling.append(enabled); return true }
    func setResolution(_ resolution: Double) -> Bool { resolutions.append(resolution); return true }
    func setAcceleration(_ acceleration: Double) -> Bool { true }
    func restore() -> Bool { true }
}

@MainActor
final class MouseControllerTests: XCTestCase {
    private let liftID = UUID(uuidString: "5B1A0001-0000-4000-8000-000000000004")!
    private let lift = DeviceIdentity(
        category: .mouse, vendorID: 0x046D, productID: 0xB031, serialNumber: "SERIAL01", name: "LIFT")
    private var fileURL: URL!
    private var store: SettingsStore!
    private var box: MouseSettingsBox!
    private var target: FakePointerTarget!
    private var controller: MouseController!

    override func setUp() async throws {
        fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mouse-controller-\(UUID().uuidString)/settings.json")
        store = SettingsStore(fileURL: fileURL)
        try store.save(AppSettings(mouse: SampleMouse.settings))
        box = MouseSettingsBox(store.settings.mouse)
        target = FakePointerTarget()
        let target = target!
        let lift = lift
        controller = MouseController(
            store: store, box: box, applier: PointerApplier(),
            targets: { [(lift, target)] }, isAvailable: true)
        controller.setConnected([lift])
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
    }

    private func liftProfile() -> MouseProfile {
        controller.settings.profiles.first { $0.id == liftID }!
    }

    func testEditingMultiplierSavesAndClamps() {
        var profile = liftProfile()
        profile.scroll.modifiers[.option] = .changeSpeed(multiplier: 3.0)
        controller.update(profile)
        XCTAssertEqual(storedLift().scroll.modifiers[.option], .changeSpeed(multiplier: 3.0))

        profile.scroll.modifiers[.option] = .changeSpeed(multiplier: 0)
        controller.update(profile)
        XCTAssertEqual(storedLift().scroll.modifiers[.option], .changeSpeed(multiplier: 0.1))
        XCTAssertEqual(box.get().profiles.first { $0.id == liftID }?.scroll.modifiers[.option],
                       .changeSpeed(multiplier: 0.1), "the box gets the clamped value")
        XCTAssertEqual(liftProfile().scroll.modifiers[.option], .changeSpeed(multiplier: 0.1))
    }

    private func storedLift() -> MouseProfile {
        let reloaded = SettingsStore(fileURL: fileURL)
        reloaded.load()
        return reloaded.settings.mouse.profiles.first { $0.id == liftID }!
    }

    func testChangingSpeedReappliesToConnectedDevice() {
        var profile = liftProfile()
        profile.pointer = PointerSettings(disableAcceleration: false, speed: 0.6)
        controller.update(profile)
        XCTAssertEqual(target.resolutions, [PointerMath.resolution(forSpeed: 0.6)])
    }

    func testSaveFailureIsSurfacedAndNothingApplied() throws {
        try FileManager.default.removeItem(at: fileURL)
        try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: true)
        let before = box.get()
        var profile = liftProfile()
        profile.pointer = PointerSettings(disableAcceleration: false, speed: 0.6)
        controller.update(profile)
        XCTAssertNotNil(controller.saveError)
        XCTAssertEqual(box.get(), before)
        XCTAssertTrue(target.resolutions.isEmpty)
    }

    func testConnectedStatusAndDevicesWithoutOwnProfile() {
        XCTAssertTrue(controller.isConnected(liftProfile()))
        let receiver = controller.settings.profiles.first { $0.name == "USB Receiver" }!
        XCTAssertFalse(controller.isConnected(receiver))
        XCTAssertTrue(controller.devicesWithoutProfile.isEmpty)

        let other = DeviceIdentity(category: .mouse, vendorID: 0x1234, productID: 0x5678, serialNumber: "S1",
            name: "Other")
        controller.setConnected([lift, other])
        XCTAssertEqual(controller.devicesWithoutProfile, [other])
    }

    func testAddProfileMatchesDeviceWithAllFieldsInherited() {
        let other = DeviceIdentity(category: .mouse, vendorID: 0x1234, productID: 0x5678, serialNumber: "S1",
            name: "Other")
        controller.setConnected([lift, other])
        controller.addProfile(for: other)
        let added = controller.settings.profiles.last!
        XCTAssertEqual(added.name, "Other")
        XCTAssertEqual(added.match, DeviceMatch(category: .mouse, vendorID: 0x1234, productID: 0x5678,
            serialNumber: "S1"))
        XCTAssertEqual(added.pointer, PointerSettings())
        XCTAssertEqual(added.scroll, ScrollSettings())
        XCTAssertEqual(controller.path, [added.id])
        XCTAssertTrue(controller.devicesWithoutProfile.isEmpty)
        XCTAssertEqual(box.get().profiles.last?.id, added.id)
    }

    private func inherited(_ profile: MouseProfile) -> ScrollSettings {
        ProfileResolver.inherited(before: profile.id, in: controller.settings.profiles).settings.scroll
    }

    func testChoosingSystemOnLiftPassesVerticalScrollThrough() {
        var profile = liftProfile()
        XCTAssertEqual(profile.verticalScrollMode, .linear)
        profile.setVerticalScrollMode(.system, inherited: inherited(profile))
        controller.update(profile)

        XCTAssertEqual(liftProfile().verticalScrollMode, .system)
        let scroll = ProfileResolver.resolve(for: lift, profiles: controller.settings.profiles).scroll
        XCTAssertEqual(scroll.acceleration.vertical, 1)
        XCTAssertEqual(scroll.speed.vertical, 0)
        // Only the (inherited and own) reversal is left: a notch comes out the same size, flipped.
        let notch = ScrollDelta(lineY: -1, pointY: -1, fixedY: -0.1)
        XCTAssertEqual(ScrollTransform.apply(notch, settings: scroll, modifiers: []),
                       ScrollDelta(lineY: 1, pointY: 1, fixedY: 0.1))
    }

    func testInheritingVerticalScrollFallsBackToAnyMouse() {
        var profile = liftProfile()
        profile.setVerticalScrollMode(.inherit, inherited: inherited(profile))
        controller.update(profile)
        XCTAssertEqual(liftProfile().verticalScrollMode, .inherit)
        let scroll = ProfileResolver.resolve(for: lift, profiles: controller.settings.profiles).scroll
        XCTAssertEqual(scroll.acceleration.vertical, 0)
        XCTAssertEqual(scroll.speed.vertical, 15)
    }

    func testLiftOptionShowsInheritAndInheritRemovesOwnEntry() {
        var profile = liftProfile()
        XCTAssertEqual(ModifierChoice(profile.scroll.modifiers[.option]), .inherit)
        XCTAssertEqual(inherited(profile).modifiers[.option], .changeSpeed(multiplier: 2.5))

        profile.setModifier(.nothing, for: .option, inherited: inherited(profile))
        controller.update(profile)
        XCTAssertEqual(ProfileResolver.resolve(for: lift,
            profiles: controller.settings.profiles).scroll.modifiers[.option],
                       ModifierAction.none)

        profile = liftProfile()
        profile.setModifier(.inherit, for: .option, inherited: inherited(profile))
        controller.update(profile)
        XCTAssertNil(storedLift().scroll.modifiers[.option])
        XCTAssertEqual(ProfileResolver.resolve(for: lift,
            profiles: controller.settings.profiles).scroll.modifiers[.option],
                       .changeSpeed(multiplier: 2.5))
    }

    func testChangeSpeedStartsFromInheritedMultiplier() {
        var profile = liftProfile()
        profile.setModifier(.changeSpeed, for: .option, inherited: inherited(profile))
        XCTAssertEqual(profile.scroll.modifiers[.option], .changeSpeed(multiplier: 2.5))
    }

    func testTrackpadAccelerationIsShownAsScaled() {
        let trackpad = controller.settings.profiles.first { $0.match.category == .trackpad }!
        XCTAssertEqual(trackpad.verticalScrollMode, .scaled(1.5))
    }

    func testDeviceRowsListSpecificProfilesInOrder() {
        let rows = controller.deviceRows
        XCTAssertEqual(rows.map(\.name), ["USB Receiver", "Built-in Trackpad", "LIFT"])
        XCTAssertEqual(rows.map(\.isConnected), [false, false, true])
        XCTAssertEqual(rows.map(\.subtitle), ["not connected", "not connected", "connected"])
        XCTAssertEqual(rows.map(\.symbol), ["computermouse", "rectangle.and.hand.point.up.left", "computermouse"])
    }

    func testAnyMouseIsADefaultRow() {
        XCTAssertEqual(controller.defaultRows.map(\.name), ["Any mouse"])
        XCTAssertEqual(controller.defaultRows.first?.subtitle, "defaults for every mouse")
    }

    func testRefreshDropsPathToMissingProfile() throws {
        controller.navigate(to: [UUID()])
        controller.refresh()
        XCTAssertEqual(controller.path, [])
        controller.navigate(to: [liftID])
        controller.refresh()
        XCTAssertEqual(controller.path, [liftID])
    }
}
