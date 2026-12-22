import DeskhandCore
import XCTest
@testable import DeskhandApp

@MainActor
final class DeviceRouterTests: XCTestCase {
    private let lift = DeviceIdentity(
        category: .mouse, vendorID: 0x046D, productID: 0xB031, serialNumber: "SERIAL01", name: "LIFT")

    func testUnknownSenderFallsBackToCategoryProfile() {
        let router = DeviceRouter()

        let mouse = router.identity(senderID: 42, isContinuous: false)
        XCTAssertEqual(mouse.category, .mouse)
        XCTAssertEqual(mouse.vendorID, 0)
        XCTAssertEqual(mouse.productID, 0)

        let trackpad = router.identity(senderID: 42, isContinuous: true)
        XCTAssertEqual(trackpad.category, .trackpad)
        XCTAssertEqual(trackpad.vendorID, 0)
        XCTAssertEqual(trackpad.productID, 0)
    }

    func testMissingSenderFallsBackToCategoryProfile() {
        let router = DeviceRouter()
        XCTAssertEqual(router.identity(senderID: nil, isContinuous: false).category, .mouse)
        XCTAssertEqual(router.identity(senderID: nil, isContinuous: true).category, .trackpad)
    }

    func testLastSeenDeviceIsUsedForUnknownSender() {
        let router = DeviceRouter()
        router.update(devices: [7: lift])

        XCTAssertEqual(router.identity(senderID: 7, isContinuous: false), lift)
        XCTAssertEqual(router.identity(senderID: 99, isContinuous: false), lift)
    }

    func testContinuousEventNeverResolvesToMouseAfterMouseWasLastSeen() {
        let router = DeviceRouter()
        router.update(devices: [7: lift])

        _ = router.identity(senderID: 7, isContinuous: false)

        XCTAssertEqual(router.identity(senderID: 99, isContinuous: true).category, .trackpad)
    }

    func testContinuousEventFromKnownMouseIsNotReusedForUnknownContinuousSender() {
        let router = DeviceRouter()
        router.update(devices: [7: lift])

        _ = router.identity(senderID: 7, isContinuous: true)

        XCTAssertEqual(router.identity(senderID: 99, isContinuous: true).category, .trackpad)
    }

    func testKnownSenderMapsToItsDeviceRegardlessOfContinuity() {
        let router = DeviceRouter()
        router.update(devices: [7: lift])
        XCTAssertEqual(router.identity(senderID: 7, isContinuous: true), lift)
    }

    func testRemovedDeviceIsNoLongerUsedAsLastSeen() {
        let router = DeviceRouter()
        router.update(devices: [7: lift])
        _ = router.identity(senderID: 7, isContinuous: false)

        router.update(devices: [:])

        let fallback = router.identity(senderID: 99, isContinuous: false)
        XCTAssertEqual(fallback.category, .mouse)
        XCTAssertEqual(fallback.vendorID, 0)
    }
}
