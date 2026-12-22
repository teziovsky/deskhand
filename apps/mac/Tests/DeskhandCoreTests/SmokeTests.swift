import XCTest
@testable import DeskhandCore

final class SmokeTests: XCTestCase {
    func testBundleIdentifier() {
        XCTAssertEqual(DeskhandCore.bundleID, "com.teziovsky.deskhand")
    }
}
