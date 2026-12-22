import XCTest
import DeskhandCore
@testable import DeskhandApp

@MainActor
final class HIDPointerDevicesTests: XCTestCase {
    func testBuiltInMultitouchServiceIsTrackpadWithZeroIDs() {
        let properties: [String: Any] = [
            "Built-In": true,
            "Product": "Apple Internal Keyboard / Trackpad",
            "DeviceUsagePairs": [
                ["DeviceUsagePage": 1, "DeviceUsage": 2],
                ["DeviceUsagePage": 13, "DeviceUsage": 5]
            ]
        ]
        let identity = HIDPointerDevices.identity { properties[$0] }
        XCTAssertEqual(identity, DeviceIdentity(
            category: .trackpad, vendorID: 0, productID: 0, name: "Apple Internal Keyboard / Trackpad"))
    }

    func testBluetoothMouseIsMouseWithItsIDs() {
        let properties: [String: Any] = [
            "VendorID": 0x046D, "ProductID": 0xB031, "SerialNumber": "SERIAL01", "Product": "LIFT",
            "Transport": "Bluetooth Low Energy",
            "DeviceUsagePairs": [["DeviceUsagePage": 1, "DeviceUsage": 2]]
        ]
        let identity = HIDPointerDevices.identity { properties[$0] }
        XCTAssertEqual(identity, DeviceIdentity(
            category: .mouse, vendorID: 0x046D, productID: 0xB031, serialNumber: "SERIAL01", name: "LIFT"))
    }

    func testExternalTouchPadIsNotTheBuiltInTrackpad() {
        let properties: [String: Any] = [
            "Built-In": false, "VendorID": 0x05AC, "ProductID": 0x0265,
            "DeviceUsagePairs": [["DeviceUsagePage": 13, "DeviceUsage": 5]]
        ]
        XCTAssertEqual(HIDPointerDevices.identity { properties[$0] }.category, .mouse)
    }

    func testIOFixedConversion() {
        XCTAssertEqual(HIDPointerTarget.toFixed(400), 26_214_400)
        XCTAssertEqual(HIDPointerTarget.fromFixed(26_214_400), 400)
        XCTAssertEqual(HIDPointerTarget.toFixed(-1), -65536)
    }
}
