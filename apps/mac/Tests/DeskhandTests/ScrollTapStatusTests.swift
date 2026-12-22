import XCTest
@testable import DeskhandApp

@MainActor
final class ScrollTapStatusTests: XCTestCase {
    func testStartsOnlyWithAccessibilityAndRetriesUntilRunning() {
        let status = ScrollTapStatus()
        var attempts = 0

        status.attemptStart(accessibilityGranted: false) { attempts += 1; return true }
        XCTAssertEqual(status.state, .notRunning(.accessibilityNotGranted))
        XCTAssertEqual(attempts, 0)
        XCTAssertNotNil(status.message)

        status.attemptStart(accessibilityGranted: true) { attempts += 1; return false }
        XCTAssertEqual(status.state, .notRunning(.tapCreationFailed))

        status.attemptStart(accessibilityGranted: true) { attempts += 1; return true }
        XCTAssertEqual(status.state, .running)
        XCTAssertNil(status.message)

        status.attemptStart(accessibilityGranted: true) { attempts += 1; return true }
        XCTAssertEqual(attempts, 2, "a running tap is not started again")
    }

    func testRevocationStopsTheTapSoAReGrantStartsItAgain() {
        let status = ScrollTapStatus()
        status.attemptStart(accessibilityGranted: true) { true }
        var stops = 0
        status.permissionRevoked { stops += 1 }
        XCTAssertEqual(stops, 1)
        XCTAssertEqual(status.state, .notRunning(.accessibilityNotGranted))
        status.permissionRevoked { stops += 1 }
        XCTAssertEqual(stops, 1, "a tap that is not running is not stopped again")
        status.attemptStart(accessibilityGranted: true) { true }
        XCTAssertEqual(status.state, .running)
    }
}

extension ScrollTapStatusTests {
    func testSwitchedOffStopsWithoutWarningAndCanRestart() {
        let status = ScrollTapStatus()
        status.attemptStart(accessibilityGranted: true) { true }
        var stopped = 0
        status.switchedOff { stopped += 1 }
        XCTAssertEqual(stopped, 1)
        XCTAssertFalse(status.isRunning)
        XCTAssertNil(status.message)
        status.attemptStart(accessibilityGranted: true) { true }
        XCTAssertTrue(status.isRunning)
    }
}
