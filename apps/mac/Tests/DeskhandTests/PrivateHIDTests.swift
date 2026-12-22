import XCTest
@testable import DeskhandApp

@MainActor
final class PrivateHIDTests: XCTestCase {
    func testAnyMissingSymbolDisablesPrivateHID() {
        let withoutSenderID = PrivateHID.Symbols { name in
            name == "IOHIDEventGetSenderID" ? nil : dlsym(PrivateHID.defaultHandle, name)
        }
        XCTAssertNil(withoutSenderID)
    }

    func testMissingDeviceLifecycleSymbolsDisablePrivateHID() {
        for missing in [
            "IOHIDEventSystemClientSetMatchingMultiple",
            "IOHIDEventSystemClientScheduleWithDispatchQueue",
            "IOHIDServiceClientRegisterRemovalBlock"
        ] {
            let symbols = PrivateHID.Symbols { name in
                name == missing ? nil : dlsym(PrivateHID.defaultHandle, name)
            }
            XCTAssertNil(symbols, missing)
        }
    }

    func testSymbolsResolveOnThisSystem() {
        XCTAssertNotNil(PrivateHID.shared)
    }
}
