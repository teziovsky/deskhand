import XCTest
import DeskhandCore
@testable import DeskhandApp

@MainActor
final class MouseSettingsBoxTests: XCTestCase {
    func testMouseSettingsBoxReturnsLatestValue() {
        var updated = MouseSettings.defaults
        updated.profiles = []
        let box = MouseSettingsBox(.defaults)
        XCTAssertEqual(box.get(), .defaults)
        box.set(updated)
        XCTAssertEqual(box.get(), updated)
    }
}
