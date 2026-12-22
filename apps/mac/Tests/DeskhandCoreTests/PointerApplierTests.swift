import XCTest
@testable import DeskhandCore

private final class FakePointerTarget: PointerTarget {
    let original: (acceleration: Double?, resolution: Double?, linearScaling: Int?)
    private(set) var acceleration: Double?
    private(set) var resolution: Double?
    private(set) var linearScaling: Int?
    private(set) var calls: [String] = []

    init(acceleration: Double? = 0.6875, resolution: Double? = 400, linearScaling: Int? = 0) {
        original = (acceleration, resolution, linearScaling)
        self.acceleration = acceleration
        self.resolution = resolution
        self.linearScaling = linearScaling
    }

    func setLinearScaling(_ enabled: Bool) -> Bool {
        calls.append("linear(\(enabled))")
        linearScaling = enabled ? 1 : 0
        return true
    }

    func setResolution(_ value: Double) -> Bool {
        calls.append("resolution")
        resolution = value
        return true
    }

    func setAcceleration(_ value: Double) -> Bool {
        calls.append("acceleration")
        acceleration = value
        return true
    }

    func restore() -> Bool {
        calls.append("restore")
        (acceleration, resolution, linearScaling) = original
        return true
    }
}

final class PointerApplierTests: XCTestCase {
    private let applier = PointerApplier()

    func testDisableAccelerationTurnsOnLinearScaling() {
        let target = FakePointerTarget()
        XCTAssertTrue(applier.apply(PointerSettings(disableAcceleration: true, speed: 0.45), to: target))
        XCTAssertEqual(target.calls, ["linear(true)"])
        XCTAssertEqual(target.linearScaling, 1)
        XCTAssertEqual(target.resolution, 400)
    }

    func testSpeedAppliedWhenAccelerationOn() {
        let target = FakePointerTarget()
        XCTAssertTrue(applier.apply(PointerSettings(disableAcceleration: false, speed: 0.45), to: target))
        XCTAssertEqual(target.calls.first, "resolution")
        XCTAssertEqual(try XCTUnwrap(target.resolution), 85.41, accuracy: 0.01)
        XCTAssertFalse(target.calls.contains("linear(true)"))
    }

    func testSwitchingFromDisabledToSpeedTurnsLinearScalingOffFirst() {
        let target = FakePointerTarget()
        XCTAssertTrue(applier.apply(PointerSettings(disableAcceleration: true), to: target))
        XCTAssertTrue(applier.apply(PointerSettings(disableAcceleration: false, speed: 0.45), to: target))
        XCTAssertEqual(Array(target.calls.prefix(3)), ["linear(true)", "linear(false)", "resolution"])
    }

    func testRestoreWritesOriginalValues() {
        let target = FakePointerTarget()
        XCTAssertTrue(applier.apply(PointerSettings(disableAcceleration: false, speed: 0.45), to: target))
        XCTAssertTrue(applier.restore(target))
        XCTAssertEqual(target.calls.last, "restore")
        XCTAssertEqual(target.acceleration, target.original.acceleration)
        XCTAssertEqual(target.resolution, target.original.resolution)
        XCTAssertEqual(target.linearScaling, target.original.linearScaling)
    }

    func testReapplyingSameSettingsIsNoOp() {
        let target = FakePointerTarget()
        let settings = PointerSettings(disableAcceleration: true, speed: 0.45)
        XCTAssertTrue(applier.apply(settings, to: target))
        XCTAssertTrue(applier.apply(settings, to: target))
        XCTAssertEqual(target.calls, ["linear(true)"])
    }

    func testEmptySettingsOnUntouchedTargetWriteNothing() {
        let target = FakePointerTarget()
        XCTAssertTrue(applier.apply(PointerSettings(), to: target))
        XCTAssertTrue(applier.restore(target))
        XCTAssertEqual(target.calls, [])
    }

    func testClearingSettingsRestoresTouchedTarget() {
        let target = FakePointerTarget()
        XCTAssertTrue(applier.apply(PointerSettings(disableAcceleration: true), to: target))
        XCTAssertTrue(applier.apply(PointerSettings(), to: target))
        XCTAssertEqual(target.calls, ["linear(true)", "restore"])
        XCTAssertEqual(target.linearScaling, 0)
    }
}
