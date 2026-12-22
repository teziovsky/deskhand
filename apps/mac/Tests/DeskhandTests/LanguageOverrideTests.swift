import XCTest
@testable import DeskhandApp

final class LanguageOverrideTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "LanguageOverrideTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testSystemRemovesOverride() {
        defaults.set(["pl"], forKey: "AppleLanguages")
        LanguageOverride.apply(.system, defaults: defaults)
        // `object(forKey:)` would fall back to the global domain, so inspect the suite's own domain.
        XCTAssertNil(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"])
    }

    func testPolishSetsAppleLanguages() {
        LanguageOverride.apply(.polish, defaults: defaults)
        XCTAssertEqual(defaults.array(forKey: "AppleLanguages") as? [String], ["pl"])
    }

    func testEnglishSetsAppleLanguages() {
        LanguageOverride.apply(.english, defaults: defaults)
        XCTAssertEqual(defaults.array(forKey: "AppleLanguages") as? [String], ["en"])
    }
}
